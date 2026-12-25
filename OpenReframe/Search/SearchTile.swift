// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Behind the last Shot as long as not all of them are found: how far the search is, or a way to go on with it. Alone in
/// its view, because it changes with every step.
struct SearchTile: View {
    let project: OpenProject
    /// Of the ring, in points.
    var ring: CGFloat = 28

    var body: some View {
        if project.searchProblem == nil {
            let share = project.shareSearched
            tile {
                Ring(share: share, size: ring)
                Text(verbatim: Texts.percent(share))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Schnitte werden gesucht")
            .accessibilityValue(Texts.percent(share))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("search")
        } else {
            Button(action: project.tryAgain) {
                tile {
                    Icon(.iconAgain)
                    Text("Weiter")
                }
            }
            .buttonStyle(.tap)
            .accessibilityLabel("Weitersuchen")
        }
    }

    private func tile(@ViewBuilder _ content: () -> some View) -> some View {
        // A wide tile is not high enough for both.
        let layout = project.project.targetRatio.value > 1.2 ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(VStackLayout(spacing: 7))
        return layout { content() }
            .lettering(.stripNumber)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.line, lineWidth: 1.5) }
    }
}

/// How far the search is, as a circle that closes.
struct Ring: View {
    let share: Double
    let size: CGFloat
    var track = Color.line

    var body: some View {
        let circle = Circle().inset(by: size * 2.5 / 28), width = size * 3 / 28
        ZStack {
            circle.stroke(track, lineWidth: width)
            circle.trim(from: 0, to: share).stroke(style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
