// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// A button at the edge of the picture.
struct PictureButton: View {
    let icon: ImageResource
    var isOn = false
    let action: () -> Void

    var body: some View {
        let fill: Color = isOn ? .frame : .onFrame.opacity(0.6)
        Button(action: action) {
            Icon(icon, size: 24)
                .frame(minWidth: 36, minHeight: 36)
                .foregroundStyle(isOn ? .onFrame : .overPicture)
                .background(fill, in: .rect(cornerRadius: 10))
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.tap)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Which app's interface lies over the picture.
struct OverlayButton: View {
    let editing: Editing
    @State private var isChoosing = false

    var body: some View {
        PictureButton(icon: .iconOverlay, isOn: editing.overlay != nil) { isChoosing = true }
            .accessibilityLabel("Oberfläche einer App über dem Bild")
            .accessibilityValue(editing.overlay?.name ?? "Aus")
            .accessibilityIdentifier("overlay")
            .popover(isPresented: $isChoosing, arrowEdge: .leading) {
                OverlayChoice(chosen: editing.overlay) { overlay in
                    editing.overlay = overlay
                    isChoosing = false
                }
            }
    }
}

private struct OverlayChoice: View {
    let chosen: AppOverlay?
    let choose: (AppOverlay?) -> Void
    @ScaledMetric private var width: CGFloat = 206

    var body: some View {
        // Scrolls only if there is not enough room, with very large text.
        ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }
        }
        .frame(width: min(width, 300))
        .foregroundStyle(.text)
        .presentationCompactAdaptation(.popover)
        .presentationBackground(.panel)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Zeigt, was die App später verdeckt. Kommt nicht in den Film.")
                .lettering(.choiceNote)
                .foregroundStyle(.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(EdgeInsets(top: 6, leading: 14, bottom: 4, trailing: 14))
            row("Aus", nil)
            ForEach(AppOverlay.allCases, id: \.self) { row($0.name, $0) }
        }
        .padding(.vertical, 6)
    }

    private func row(_ name: String, _ overlay: AppOverlay?) -> some View {
        let isChosen = overlay == chosen
        return Button { choose(overlay) } label: {
            HStack(spacing: 8) {
                Text(verbatim: name).lettering(isChosen ? .heading : .choiceRow).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isChosen { Icon(.iconCheck, size: 18) }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
        }
        .buttonStyle(.tap)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
