// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The search for Cuts, with the Shots it has found so far.
struct SearchScreen: View {
    let project: OpenProject
    let cancel: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let (range, rate) = (project.project.range, project.project.timeline.rate)
        // The last Shot may still go on. It has a tile, but no picture and no number, and does not count yet.
        let count = max(0, project.found.count - 1)
        Page { _ in
            VStack(alignment: .leading, spacing: 8) {
                Title("Schnitte werden gesucht")
                FileName(project.project.name)
            }
            ProgressBlock(
                fraction: Double(project.done) / Double(range.count),
                left: count == 1 ? "1 Shot gefunden" : "\(count) Shots gefunden",
                right: "bei \(Texts.clock(rate.seconds(of: project.done))) von \(Texts.clock(rate.seconds(of: range.count)))"
            )
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 8, alignment: .top), count: typeSize.isAccessibilitySize ? 3 : 6), spacing: 10) {
                ForEach(Array(project.found.enumerated()), id: \.element.lowerBound) { index, shot in
                    ShotTile(project: project, frames: shot, framing: .centred, number: index + 1, isOpen: index == count)
                }
            }
        } bottom: {
            Note("Alles läuft auf deinem Handy. Wechselst du die App, geht es danach an derselben Stelle weiter.")
            Button("Abbrechen", action: cancel).buttonStyle(.wide(.quiet))
        }
    }
}
