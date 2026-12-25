// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// "Welchen Teil brauchst du?", before the search for Cuts in a long video.
struct RangeScreen: View {
    let project: OpenProject
    let close: () -> Void
    @State private var pick: RangePick
    @State private var player: PartPlayer?
    @State private var strip: [Int: CGImage] = [:]

    private static let stripCount = 9

    init(project: OpenProject, close: @escaping () -> Void) {
        (self.project, self.close) = (project, close)
        let (timeline, range) = (project.project.timeline, project.project.range)
        // The whole video is what a new Project has. Nobody picked that.
        _pick = State(initialValue: RangePick(length: timeline.length, rate: timeline.rate, range: range.count == timeline.length ? nil : range))
    }

    var body: some View {
        let seconds = { (frames: Int) in pick.rate.seconds(of: frames) }
        Page(spacing: 14) { height in
            VStack(alignment: .leading, spacing: 8) {
                Title("Welchen Teil brauchst du?")
                Text("Dein Video dauert \(Texts.minutes(seconds(pick.length))). Mit einem kurzen Teil geht es viel schneller.")
                    .lettering(.body).foregroundStyle(.muted)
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
            Note("Ausgewählt: \(chosen)")
            Button("Verarbeitung starten") { project.start(pick.range) }.buttonStyle(.wide(.main))
            HStack(spacing: 0) {
                Button("Ganzes Video") { pick.takeAll() }
                Button("Anderes Video", action: close)
            }
            .buttonStyle(.wide(.quiet))
        }
        .task(id: project.returns) {
            await project.open()
            guard !Task.isCancelled, let source = project.source else { return }
            if player == nil { player = PartPlayer(source, frame: pick.range.lowerBound) }
            let places = (0 ..< Self.stripCount).filter { strip[$0] == nil }
            let frames = places.map { (2 * $0 + 1) * pick.length / (2 * Self.stripCount) }
            for await picture in source.pictures(at: frames, longSide: 240) {
                if let index = frames.firstIndex(of: picture.frame) { strip[places[index]] = picture.image }
            }
        }
        .onDisappear { player?.stop() }
    }

    private var chosen: String {
        let seconds = pick.rate.seconds(of: pick.range.count)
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
