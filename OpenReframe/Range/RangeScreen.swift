// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// After every import, before the search for Cuts. A long video asks for a part, of any other the whole is picked and one
/// tap goes on. That does not wait until the video is open.
struct RangeScreen: View {
    let project: OpenProject
    let close: () -> Void
    @State private var pick: RangePick
    @State private var player: PartPlayer?
    @State private var strip: [Int: CGImage] = [:]

    private static let stripCount = 9

    init(project: OpenProject, close: @escaping () -> Void) {
        (self.project, self.close) = (project, close)
        _pick = State(initialValue: RangePick(project.project))
    }

    var body: some View {
        let seconds = { (frames: Int) in pick.rate.seconds(of: frames) }
        Page(spacing: 14) { height in
            VStack(alignment: .leading, spacing: 8) {
                Title(pick.isLong ? "Welchen Teil brauchst du?" : "Alles oder nur ein Teil?")
                explanation.lettering(.body).foregroundStyle(.muted)
            }
            // On the smallest iPhone the picture is what gets smaller, so that everything stays on one page.
            preview.frame(height: min(max(height - 486, 120), 205)).padding(.horizontal, -4)
            FilmStrip(pick: $pick, pictures: strip, count: Self.stripCount) { player?.show(frame(at: $0)) }
                .padding(.horizontal, 10)
            HStack(spacing: 8) {
                time("Anfang", .start, seconds(pick.range.lowerBound))
                time("Ende", .end, seconds(pick.range.upperBound))
            }
        } bottom: {
            Note(pick.isWhole && !pick.isLong ? "Ausgewählt: das ganze Video" : "Ausgewählt: \(clock(pick.range.count))")
            Button(pick.isLong ? "Verarbeitung starten" : "Weiter") { project.start(pick.range) }.buttonStyle(.wide(.main))
            HStack(spacing: 0) {
                if pick.isLong { Button("Ganzes Video") { pick.takeAll() } }
                Button("Anderes Video", action: close)
            }
            .buttonStyle(.wide(.quiet))
        }
        .task(id: project.returns) {
            await project.open()
            guard !Task.isCancelled, let source = project.source else { return }
            if player == nil { player = PartPlayer(source, frame: pick.range.lowerBound) }
            let places = (0 ..< Self.stripCount).filter { strip[$0] == nil }
            // Not as far off as the next one. In a very short video several places show the same frame.
            let frame = { (place: Int) in (2 * place + 1) * pick.length / (2 * Self.stripCount) }
            for await picture in source.pictures(at: Set(places.map(frame)).sorted(), within: pick.length / (2 * Self.stripCount), longSide: 240) {
                for place in places where frame(place) == picture.frame { strip[place] = picture.image }
            }
        }
        .onDisappear { player?.stop() }
    }

    private var explanation: Text {
        if pick.isLong { return Text("Dein Video dauert \(Texts.minutes(pick.rate.seconds(of: pick.length))). Mit einem kurzen Teil geht es viel schneller.") }
        if pick.canBeShorter { return Text("Dein Video dauert \(clock(pick.length)). Zieh an den Enden, wenn du nicht alles brauchst.") }
        return Text("Dein Video dauert höchstens eine Sekunde. Kürzer geht es nicht.")
    }

    private func clock(_ frames: Int) -> String {
        let seconds = pick.rate.seconds(of: frames)
        return "\(Texts.clock(seconds)) \(seconds < 3600 ? "Minuten" : "Stunden")"
    }

    /// The first or the last picture of the part.
    private func frame(at edge: RangePick.Edge) -> Int { edge == .start ? pick.range.lowerBound : pick.range.upperBound - 1 }

    private var preview: some View {
        ZStack(alignment: .bottom) {
            Color.stage
            if let player {
                PlayerPicture(player: player.player)
                HStack {
                    Button { player.toggle(in: pick.range) } label: {
                        Icon(player.isPlaying ? .iconPause : .iconPlay).frame(minWidth: 44, minHeight: 44).background(.stage.opacity(0.6), in: .circle)
                    }
                    .buttonStyle(.tap)
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Teil abspielen")
                    Spacer()
                    Text(verbatim: Texts.clock(pick.rate.seconds(of: player.frame))).lettering(.overPicture).shadow(color: .stage, radius: 2)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.overPicture)
                .padding(8)
            }
        }
        .clipShape(.rect(cornerRadius: 8))
    }

    private func time(_ name: LocalizedStringKey, _ edge: RangePick.Edge, _ seconds: Double) -> some View {
        HStack(spacing: 0) {
            step(.iconLeft, edge, -1).accessibilityLabel(edge == .start ? "Anfang eine Sekunde früher" : "Ende eine Sekunde früher")
            VStack(spacing: 0) {
                Text(name).lettering(.fieldName).foregroundStyle(.muted)
                Text(verbatim: Texts.clock(seconds)).lettering(.fieldValue)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(edge == .start ? "start" : "end")
            step(.iconRight, edge, 1).accessibilityLabel(edge == .start ? "Anfang eine Sekunde später" : "Ende eine Sekunde später")
        }
        .frame(minHeight: 62)
        .background(.panel, in: .rect(cornerRadius: Look.radius))
    }

    private func step(_ icon: ImageResource, _ edge: RangePick.Edge, _ seconds: Int) -> some View {
        Button {
            pick.step(edge, seconds: seconds)
            player?.show(frame(at: edge))
        } label: {
            Icon(icon, size: 18).foregroundStyle(.muted).frame(width: 44).frame(minHeight: 62)
        }
        .buttonStyle(.tap)
        .buttonRepeatBehavior(.enabled)
    }
}
