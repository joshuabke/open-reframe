// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// "[" or "]" at its end of the bar: the Movement starts or ends where the video stands, and that end is picked.
struct EndButton: View {
    let editing: Editing
    let end: Framing.End
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let isPicked = editing.end == end
        Button { editing.setTime(of: end) } label: { EndButtonFace(end: end, isPicked: isPicked).opacity(isEnabled ? 1 : 0.35) }
            .buttonStyle(.tap)
            .accessibilityLabel(end == .start ? "Start hierher setzen, jetzt bei \(editing.secondsOfEnd(end))" : "Ende hierher setzen, jetzt bei \(editing.secondsOfEnd(end))")
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .accessibilityIdentifier(end == .start ? "set-start" : "set-end")
    }
}

/// How it looks, without a video.
struct EndButtonFace: View {
    let end: Framing.End
    let isPicked: Bool

    var body: some View {
        Bracket().stroke(isPicked ? .onFrame : end.colour, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            .frame(width: 8, height: 19)
            .scaleEffect(x: end == .start ? 1 : -1)
            .frame(width: 36, height: 36)
            .background(isPicked ? end.colour : .overPicture.opacity(0.1), in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.overPicture.opacity(isPicked ? 0 : 0.3)) }
            .frame(width: 44, height: 44)
    }

    /// The left one.
    private struct Bracket: Shape {
        func path(in space: CGRect) -> Path {
            // The line lies inside.
            let (left, top, bottom) = (space.minX + 1.5, space.minY + 1.5, space.maxY - 1.5)
            return Path { path in
                path.addLines([CGPoint(x: space.maxX, y: top), CGPoint(x: left, y: top), CGPoint(x: left, y: bottom), CGPoint(x: space.maxX, y: bottom)])
            }
        }
    }
}

/// Soft or linear, among the buttons over the picture. It shows what is, not what comes.
struct CurveButton: View {
    let editing: Editing

    var body: some View {
        let isSoft = editing.shot.framing.timing.curve == .soft
        PictureButton(icon: isSoft ? .iconTempoSoft : .iconTempoLinear, action: editing.switchCurve)
            .disabled(!editing.isMovementOpen)
            .accessibilityLabel(isSoft ? "Tempo weich, auf linear umschalten" : "Tempo linear, auf weich umschalten")
            .accessibilityIdentifier("curve")
    }
}

/// At the top of the Finished View, where no box says which end is picked.
struct EndTag: View {
    let editing: Editing

    var body: some View {
        if editing.look == .finished, let end = editing.end {
            Text(end.name).lettering(.pictureTag)
                .padding(.horizontal, 7)
                .frame(minHeight: 22)
                .foregroundStyle(.onFrame)
                .background(end.colour, in: UnevenRoundedRectangle(bottomLeadingRadius: 7, bottomTrailingRadius: 7))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
