// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// At the bottom of the editor: how the Crop is found, and the scissors, which are there in every Mode.
struct ModeRow: View {
    let editing: Editing
    let openScissors: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 8) {
            // On a narrow screen there is room for the names only.
            ViewThatFits(in: .horizontal) {
                buttons(withIcons: true)
                buttons(withIcons: false)
            }
            .background(.panel, in: .rect(cornerRadius: Look.radius))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Bildmodus")
            HeaderButton(icon: .iconScissors, name: "Shot teilen oder verbinden", action: openScissors)
                .frame(minWidth: 48, maxHeight: .infinity)
                .background(.panel, in: .rect(cornerRadius: Look.radius))
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(EdgeInsets(top: 2, leading: 12, bottom: 6, trailing: 12))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func buttons(withIcons: Bool) -> some View {
        HStack(spacing: 0) {
            button(.manual, withIcons ? .iconMove : nil, "Manuell")
            button(.autoframe, withIcons ? .iconAutoframe : nil, "Autoframe")
            button(.movement, withIcons ? .iconMovement : nil, "Bewegung")
        }
    }

    private func button(_ mode: Mode, _ icon: ImageResource?, _ name: LocalizedStringKey) -> some View {
        let isOn = editing.mode == mode, isWaiting = mode == .autoframe && editing.isWaitingForCuts
        // Three names in large type do not fit beside their icons.
        let layout = typeSize > .large ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 5))
        return Button { editing.choose(mode) } label: {
            layout {
                if let icon { Icon(icon, size: 20) }
                Text(name).lettering(isOn ? .chosenMode : .mode).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.vertical, typeSize > .large ? 4 : 0)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(isOn ? .text : .muted)
            .opacity(isWaiting && !isOn ? 0.6 : 1)
            .background(isOn ? .raised : .clear, in: .rect(cornerRadius: Look.radius))
        }
        .buttonStyle(.tap)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(isWaiting ? "Geht, sobald das Ende dieses Shots gefunden ist" : "")
    }
}
