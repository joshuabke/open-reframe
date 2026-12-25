// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// At the bottom of the editor: how the Crop is found, and the scissors, which are there in every Mode. "Bewegung" follows
/// with its editor.
struct ModeRow: View {
    let editing: Editing
    let openScissors: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                button(.manual, .iconMove, "Manuell")
                button(.autoframe, .iconAutoframe, "Autoframe")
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

    private func button(_ mode: Mode, _ icon: ImageResource, _ name: LocalizedStringKey) -> some View {
        let isOn = editing.mode == mode, isWaiting = mode == .autoframe && editing.isWaitingForCuts
        return Button { editing.choose(mode) } label: {
            HStack(spacing: 5) {
                Icon(icon, size: 20)
                Text(name).lettering(isOn ? .chosenMode : .mode)
            }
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
