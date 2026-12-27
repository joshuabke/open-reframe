// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The buttons over the picture for the thumb, right above the bar and in the same order in every Mode. What is not always
/// there is at the top, so the others stay where they are.
struct ThumbButtons: View {
    let editing: Editing
    /// Two beside each other, on a low screen.
    let isInPairs: Bool
    @Binding var isChoosingOverlay: Bool

    var body: some View {
        FromTheCorner(columns: isInPairs ? 2 : 1) {
            if editing.canShowOverlay { OverlayButton(editing: editing, isChoosing: $isChoosingOverlay) }
            buttonOfTheMode
            PictureButton(icon: .iconReset, action: editing.centre).disabled(!editing.canCentre).accessibilityLabel("Ausschnitt zurücksetzen")
            lookButton
            BarButton(editing: editing)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// At most one, for what belongs to this Mode alone.
    @ViewBuilder private var buttonOfTheMode: some View {
        if editing.modeAround == .movement {
            CurveButton(editing: editing)
        } else if editing.modeAround == .autoframe {
            AttentionButton(editing: editing)
        }
    }

    private var lookButton: some View {
        let isWhole = editing.look == .whole
        return PictureButton(icon: isWhole ? .iconFinished : .iconWhole) { editing.look = isWhole ? .finished : .whole }
            .accessibilityLabel(isWhole ? "Fertiges Bild zeigen" : "Ganzes Bild zeigen")
    }
}

/// Switches the bar between the Shot and the whole video, and says where in it the picture is. A view of its own, because
/// it changes with every picture.
private struct BarButton: View {
    let editing: Editing

    var body: some View {
        let isWhole = editing.showsWholeVideo, seconds = editing.project.project.timeline.rate.seconds(of: editing.player.frame - editing.stretch.frames.lowerBound)
        let time = isWhole ? Texts.clock(seconds) : Texts.length(seconds)
        Button(action: editing.switchBar) { BarButtonFace(time: time) }
            .buttonStyle(.tap)
            .accessibilityLabel(isWhole ? "Leiste zeigt das ganze Video, auf den Shot umschalten" : "Leiste zeigt den Shot, auf das ganze Video umschalten")
            .accessibilityValue(time)
            .accessibilityIdentifier("bar-switch")
    }
}

/// How it looks, without a video.
struct BarButtonFace: View {
    let time: String
    var ground: Color = .onFrame.opacity(0.6)
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 38

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: time).lettering(.buttonTime).lineLimit(1).minimumScaleFactor(0.6)
            Icon(.iconSwitch, size: 15)
        }
        .frame(width: width)
        .frame(minHeight: 40)
        .foregroundStyle(.overPicture)
        .background(ground, in: .rect(cornerRadius: 10))
        .frame(minWidth: 44, minHeight: 44)
    }
}

/// Equal places, filled from the lower right: the last view lies in the corner, the ones before to the left and then above.
private struct FromTheCorner: Layout {
    let columns: Int
    private let spacing: CGFloat = 2

    private func place(_ subviews: Subviews) -> CGSize {
        subviews.map { $0.sizeThatFits(.unspecified) }.reduce(.zero) { CGSize(width: max($0.width, $1.width), height: max($0.height, $1.height)) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let place = place(subviews), (rows, columns) = ((subviews.count + columns - 1) / columns, min(subviews.count, columns))
        let length = { (count: Int, side: CGFloat) in max(0, CGFloat(count) * (side + spacing) - spacing) }
        return CGSize(width: length(columns, place.width), height: length(rows, place.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let place = place(subviews)
        for (index, view) in subviews.reversed().enumerated() {
            let (row, column) = (CGFloat(index / columns), CGFloat(index % columns))
            let centre = CGPoint(x: bounds.maxX - place.width / 2 - column * (place.width + spacing), y: bounds.maxY - place.height / 2 - row * (place.height + spacing))
            view.place(at: centre, anchor: .center, proposal: .unspecified)
        }
    }
}
