// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Below the picture: how the Crop is found. "Bewegung" follows with its editor.
struct ModeRow: View {
    let editing: Editing

    var body: some View {
        HStack(spacing: 0) {
            button(.manual, .iconMove, "Manuell")
            button(.autoframe, .iconAutoframe, "Autoframe")
        }
        .background(.panel, in: .rect(cornerRadius: Look.radius))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bildmodus")
    }

    private func button(_ mode: Mode, _ icon: ImageResource, _ name: LocalizedStringKey) -> some View {
        let isOn = editing.mode == mode, isWaiting = mode == .autoframe && editing.isWaitingForCuts
        return Button { editing.choose(mode) } label: {
            HStack(spacing: 7) {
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
        .accessibilityHint(!isWaiting ? "" : editing.isAll ? "Geht, sobald alle Schnitte gefunden sind" : "Geht, sobald das Ende dieses Shots gefunden ist")
    }
}
