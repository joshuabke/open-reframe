// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Beside the bar, at the side where the end lies: picks it and goes to its frame.
struct EndButton: View {
    let editing: Editing
    let end: Framing.End
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let isPicked = editing.end == end
        Button { editing.switchEnd(end) } label: {
            Text(end.name).lettering(.overPicture)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minHeight: 32)
                .foregroundStyle(isPicked ? .onFrame : .overPicture)
                .background(isPicked ? .frame : .stage.opacity(0.55), in: .rect(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.overPicture.opacity(isPicked ? 0 : 0.4)) }
                .frame(minHeight: 44)
        }
        .buttonStyle(.tap)
        .opacity(isEnabled ? 1 : 0.35)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityHint("Verschieben und Zoomen gilt dann nur dafür")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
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
