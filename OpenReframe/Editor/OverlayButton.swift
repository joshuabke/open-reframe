// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// A button at the edge of the picture.
struct PictureButton: View {
    let icon: ImageResource
    var isOn = false
    /// Behind the icon as long as it is off.
    var ground: Color = .onFrame.opacity(0.6)
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let fill = isOn ? .frame : ground
        Button(action: action) {
            Icon(icon, size: 24)
                .opacity(isEnabled ? 1 : 0.35)
                .frame(minWidth: 36, minHeight: 36)
                .foregroundStyle(isOn ? .onFrame : .overPicture)
                .background(fill, in: .rect(cornerRadius: 10))
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.tap)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Which app's interface lies over the picture. The choice opens next to it, see `OverlayChoosing`.
struct OverlayButton: View {
    let editing: Editing
    @Binding var isChoosing: Bool

    var body: some View {
        PictureButton(icon: .iconOverlay, isOn: editing.overlay != nil) { isChoosing = true }
            .accessibilityLabel("Oberfläche einer App über dem Bild")
            .accessibilityValue(editing.overlay?.name ?? "Aus")
            .accessibilityIdentifier("overlay")
    }
}

/// The choice to the left of the buttons, up from the lowest. Until it is closed, a tap anywhere else on the screen does
/// nothing but that.
struct OverlayChoosing: ViewModifier {
    /// Where the buttons over the picture are.
    struct Place: PreferenceKey {
        static var defaultValue: Anchor<CGRect>? { nil }
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
    }

    let editing: Editing
    @Binding var isChoosing: Bool

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(Place.self) { place in
            if isChoosing, let place {
                GeometryReader { space in
                    let buttons = space[place]
                    Color.clear.contentShape(.rect).onTapGesture { isChoosing = false }.accessibilityHidden(true)
                    OverlayChoice(chosen: editing.overlay) { overlay in
                        editing.overlay = overlay
                        isChoosing = false
                    }
                    .accessibilityAction(.escape) { isChoosing = false }
                    .padding(EdgeInsets(top: 8, leading: 8, bottom: space.size.height - buttons.maxY + 4, trailing: space.size.width - buttons.minX + 4))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
        }
    }
}

private struct OverlayChoice: View {
    let chosen: AppOverlay?
    let choose: (AppOverlay?) -> Void
    @ScaledMetric private var width: CGFloat = 206
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        // With very large text on a small screen the letters are first no larger than in the messages. It scrolls only if that
        // is not enough, because nothing says that there is more below.
        ViewThatFits(in: .vertical) {
            rows
            rows.dynamicTypeSize(...DynamicTypeSize.accessibility1)
            ScrollView { rows }
        }
        // Less if there is no room for that beside the buttons.
        .frame(maxWidth: min(width, 300))
        .foregroundStyle(.text)
        .background(.panel, in: .rect(cornerRadius: Look.radius))
        .clipShape(.rect(cornerRadius: Look.radius))
        .shadow(color: .stage.opacity(0.5), radius: 12, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onAppear { isRead = true }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Zeigt, was die App später verdeckt. Kommt nicht in den Film.")
                .lettering(.choiceNote)
                .foregroundStyle(.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(EdgeInsets(top: 6, leading: 14, bottom: 4, trailing: 14))
                .accessibilityFocused($isRead)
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
