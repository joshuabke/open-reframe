// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import ReframeCore
import SwiftUI

struct ExportScreen: View {
    let project: OpenProject
    let exporting: Exporting

    var body: some View {
        switch exporting.step {
        case .choice: ExportChoice(project: project, exporting: exporting)
        case .running: ExportProgress(project: project, exporting: exporting)
        case .interrupted:
            Page { _ in
                VStack(alignment: .leading, spacing: 8) {
                    Title("Export unterbrochen")
                    ExportName(project: project.project)
                }
                Text("Open Reframe war nicht mehr geöffnet, deshalb hat iOS den Export beendet. Deine Ausschnitte sind gespeichert.").lettering(.body)
            } bottom: {
                Button("Noch einmal exportieren", action: exporting.start).buttonStyle(.wide(.main))
                Button("Zurück zum Video", action: project.showOverview).buttonStyle(.wide(.quiet))
            }
        case .problem(let problem):
            ProblemScreen(problem: problem) {
                Button("Noch einmal versuchen", action: exporting.start).buttonStyle(.wide(.main))
                Button("Zurück", action: exporting.showChoice).buttonStyle(.wide(.quiet))
            }
        case .done(let film): FinishedFilm(project: project, exporting: exporting, film: film)
        }
    }
}

private struct ExportName: View {
    let project: Project

    var body: some View { FileName("\(project.name) in \(project.targetRatio.description)") }
}

/// Size and file.
private struct ExportChoice: View {
    let project: OpenProject
    let exporting: Exporting
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isLarge = typeSize.isAccessibilitySize
        VStack(spacing: 0) {
            Header(icon: .iconLeft, name: "Zurück", back: project.showOverview) { Text("Exportieren").lettering(.header) } buttons: {}
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    card
                    choices("Größe") {
                        let (social, maximum) = (project.project.film(.social), project.project.film(.maximum))
                        choice("Social", "Für Reels, Shorts und TikTok", pixels: social, isChosen: exporting.size == .social) { exporting.size = .social }
                        choice("Maximal", "Alles, was das Original hergibt", pixels: maximum, isChosen: exporting.size == .maximum) { exporting.size = .maximum }
                    }
                    choices("Datei") {
                        let (codec, fits) = (exporting.codecThatFits, project.project.film(exporting.size).fitsH264)
                        choice("H.264", fits ? h264 : "Für diese Größe nicht möglich", isChosen: codec == .h264) { exporting.codec = .h264 }.disabled(!fits)
                        choice("HEVC, 10 Bit", hevc, isChosen: codec == .hevc) { exporting.codec = .hevc }
                    }
                    if isLarge { bottom }
                }
                .padding(.horizontal, Look.margin)
                .padding(.vertical, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
            if !isLarge { bottom.padding(.horizontal, Look.margin).padding(.top, 6).padding(.bottom, 16) }
        }
        .foregroundStyle(.text)
        .background(.ground)
        .accessibilityAction(.escape, project.showOverview)
    }

    /// What happens to HDR is said only where there is some.
    private var h264: LocalizedStringKey {
        let source = project.project.source
        return source.isHDR && !source.staysHDR(in: .h264) ? "Läuft überall, HDR wird zu normalen Farben" : "Läuft überall"
    }

    private var hevc: LocalizedStringKey {
        project.project.source.staysHDR(in: .hevc) ? "Bleibt HDR, nicht für jedes Gerät" : "Zum Weiterbearbeiten, nicht für jedes Gerät"
    }

    private var card: some View {
        let video = project.project, shot = video.shots[0]
        let seconds = video.timeline.rate.seconds(of: video.range.count)
        let ratio = video.targetRatio.value, width = 92 * min(1, ratio)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            ShotPicture(project: project, frames: shot.frames, framing: shot.framing).frame(width: width, height: width / ratio).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: video.name).lettering(.heading).lineLimit(3).truncationMode(.middle)
                Text("\(video.shots.count == 1 ? "1 Shot" : "\(video.shots.count) Shots") in \(video.targetRatio.description), \(Texts.clock(seconds.rounded()))\u{A0}\(seconds < 3600 ? "min" : "h"), \(Texts.rate(video.timeline.rate.framesPerSecond))\u{A0}Bilder/\u{2060}s\(video.source.isHDR ? ", HDR" : "")")
                    .lettering(.small).foregroundStyle(.muted)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.panel, in: .rect(cornerRadius: Look.radius))
        .accessibilityElement(children: .combine)
    }

    private func choices(_ title: LocalizedStringKey, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).lettering(.heading).accessibilityAddTraits(.isHeader)
            rows()
        }
    }

    private func choice(
        _ name: LocalizedStringKey, _ detail: LocalizedStringKey, pixels film: Project.Film? = nil, isChosen: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 14))
            layout {
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).lettering(.heading)
                    Text(detail).lettering(.small).foregroundStyle(.muted)
                }
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let film { Text(verbatim: Texts.pixels(film.width, film.height)).lettering(.choice) }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(.panel, in: .rect(cornerRadius: Look.radius))
            .overlay { if isChosen { RoundedRectangle(cornerRadius: Look.radius).strokeBorder(.strong, lineWidth: 2) } }
        }
        .buttonStyle(.tap)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var bottom: some View {
        let soft = exporting.softShots, count = project.project.shots.count
        return VStack(spacing: 8) {
            if let first = soft.first {
                HStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Icon(.iconPixels, size: 20)
                        Text(soft.count == count ? "Dein Video hat weniger Pixel als die Ausgabe." : soft.count == 1 ? "1 Shot hat weniger Pixel als die Ausgabe." : "\(soft.count) Shots haben weniger Pixel als die Ausgabe.")
                            .lettering(.message)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    if soft.count < count {
                        Button {
                            project.showOverview()
                            Task { await project.openEditor(at: .shot(first)) }
                        } label: {
                            Text("Ansehen").lettering(.overPicture).padding(.horizontal, 12).frame(minHeight: 36).background(.raised, in: .rect(cornerRadius: 10)).frame(minHeight: 44)
                        }
                        .buttonStyle(.tap)
                    }
                }
            }
            Button("Exportieren", action: exporting.start).buttonStyle(.wide(.main))
            if exporting.last != nil { Button("Letzten Export ansehen", action: exporting.showLast).buttonStyle(.wide(.quiet)) }
        }
    }
}

private struct ExportProgress: View {
    let project: OpenProject
    let exporting: Exporting

    var body: some View {
        let (range, shots) = (project.project.range, project.project.shots)
        let shot = shots.index(at: min(range.lowerBound + exporting.done, range.upperBound - 1)) ?? 0
        Page { _ in
            VStack(alignment: .leading, spacing: 8) {
                Title("Video wird erstellt")
                ExportName(project: project.project)
            }
            ProgressBlock(
                fraction: Double(exporting.done) / Double(range.count), left: "Shot \(shot + 1) von \(shots.count)",
                right: exporting.secondsLeft.map { "\(Texts.rest($0))" } ?? ""
            )
            .padding(.top, 22)
            Text("Alles läuft auf deinem Handy. Lass Open Reframe geöffnet, der Bildschirm bleibt solange an.").lettering(.body)
        } bottom: {
            Button("Abbrechen", action: exporting.cancel).buttonStyle(.wide(.quiet))
        }
    }
}

/// The film, and where it can go.
private struct FinishedFilm: View {
    let project: OpenProject
    let exporting: Exporting
    let film: Exporting.Film
    @State private var player: FilmPlayer
    @State private var isAskingToDelete = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.openURL) private var openURL

    init(project: OpenProject, exporting: Exporting, film: Exporting.Film) {
        (self.project, self.exporting, self.film) = (project, exporting, film)
        _player = State(initialValue: FilmPlayer(film.url))
    }

    var body: some View {
        VStack(spacing: 0) {
            Header(icon: .iconLeft, name: "Zurück", back: exporting.showChoice) { Text(exporting.isNew ? "Fertig" : "Letzter Export").lettering(.header) } buttons: {}
            if typeSize.isAccessibilitySize {
                ScrollView {
                    picture.frame(height: 260)
                    buttons
                }
            } else {
                picture.frame(maxHeight: .infinity)
                buttons
            }
        }
        .foregroundStyle(.text)
        .background(.ground)
        .accessibilityAction(.escape, exporting.showChoice)
        .onDisappear(perform: player.close)
        .confirmationDialog("Export löschen?", isPresented: $isAskingToDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive, action: exporting.delete)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Deine Ausschnitte bleiben, du kannst jederzeit neu exportieren. Was in Fotos liegt, bleibt auch.")
        }
        .alert("Open Reframe darf nichts in Fotos ablegen", isPresented: isSaving(.refused)) {
            Button("Einstellungen öffnen") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Erlaube es unter Fotos in den Einstellungen, oder nimm Teilen.")
        }
        .alert("Das Video ließ sich nicht sichern", isPresented: isSaving(.failed)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Vielleicht ist dein iPhone voll. Lösch etwas, das du nicht mehr brauchst, und versuch es noch einmal.")
        }
    }

    private func isSaving(_ state: Exporting.Saving) -> Binding<Bool> {
        Binding { exporting.saving == state } set: { if !$0, exporting.saving == state { exporting.saving = .not } }
    }

    private var picture: some View {
        PlayerPicture(player: player.player)
            .overlay {
                Button(action: player.toggle) {
                    Color.clear.contentShape(.rect).overlay {
                        if !player.isPlaying {
                            Icon(.iconPlay, size: 30).foregroundStyle(.overPicture).frame(width: 68, height: 68).background(.stage.opacity(0.55), in: .circle)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "Pause" : "Abspielen")
            }
            .aspectRatio(Double(film.width) / Double(film.height), contentMode: .fit)
            .clipShape(.rect(cornerRadius: 10))
            .padding(EdgeInsets(top: 4, leading: 16, bottom: 14, trailing: 16))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            Note("\(Texts.pixels(film.width, film.height)), \(film.codec == .h264 ? "H.264" : "HEVC"), \(Texts.size(film.bytes)). Liegt nur auf deinem Handy.")
            Button(action: exporting.saveToPhotos) {
                if exporting.saving == .done {
                    Text("In Fotos gesichert")
                } else {
                    Icon(.iconSave)
                    Text("In Fotos sichern")
                }
            }
            .buttonStyle(.wide(.main))
            .disabled(exporting.saving == .done || exporting.saving == .now)
            .opacity(exporting.saving == .done || exporting.saving == .now ? 0.6 : 1)
            ShareLink(item: SharedFilm(url: film.url, name: exporting.fileName), preview: SharePreview(exporting.fileName)) {
                Icon(.iconShare)
                Text("Teilen")
            }
            .buttonStyle(.wide(.plain))
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                Button("Weiter bearbeiten", action: project.showOverview).buttonStyle(.wide(.quiet))
                Button("Löschen") { isAskingToDelete = true }.buttonStyle(.wide(.danger))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }
}

/// Plays the finished film, again from the start when it is over.
@MainActor @Observable
private final class FilmPlayer {
    let player: AVPlayer
    private(set) var isPlaying = false
    private var observer: (any NSObjectProtocol)?

    init(_ url: URL) {
        player = AVPlayer(url: url)
        // It also reports a call, the end and the headphones that were pulled out.
        observer = NotificationCenter.default.addObserver(forName: AVPlayer.rateDidChangeNotification, object: player, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { self.isPlaying = self.player.rate != 0 } }
        }
    }

    func toggle() {
        if isPlaying { return player.pause() }
        Task {
            await PlayerSound.begin()
            if let end = player.currentItem?.duration, end.isNumeric, player.currentTime() >= end - CMTime(value: 1, timescale: 10) { await player.seek(to: .zero) }
            player.play()
        }
    }

    func close() {
        player.pause()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        PlayerSound.end()
    }
}
