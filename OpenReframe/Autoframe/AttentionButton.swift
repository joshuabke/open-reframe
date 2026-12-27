// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Among the buttons over the picture, only in Autoframe: what it looks at in this Shot. A tap switches and searches at once.
struct AttentionButton: View {
    let editing: Editing

    var body: some View {
        PictureButton(icon: editing.attention.icon) { editing.project.autoframing.switchAttention(in: editing.shot) }
            .disabled(editing.mode != .autoframe)
            .modifier(AttentionByVoice(attention: editing.attention))
    }
}

/// Beside "Autoframe" in the overview: what the next run looks at. A tap only switches, it would be about all Shots.
struct AttentionForAllButton: View {
    let autoframing: Autoframing

    var body: some View {
        Button(action: autoframing.switchAttention) {
            Icon(autoframing.attention.icon).frame(minWidth: 44, maxHeight: .infinity)
        }
        .buttonStyle(.tap)
        .modifier(AttentionByVoice(attention: autoframing.attention))
    }
}

private struct AttentionByVoice: ViewModifier {
    let attention: Attention

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(attention == .people ? "Autoframe achtet zuerst auf Personen. Auf Bewegung umschalten" : "Autoframe achtet auf Bewegung. Auf Personen umschalten")
            .accessibilityIdentifier("attention")
    }
}

extension Attention {
    /// There are two. One from a newer version counts as movement here.
    var other: Attention { self == .people ? .movement : .people }

    /// It shows what is, not what comes with a tap.
    var icon: ImageResource { self == .people ? .iconAttentionPeople : .iconAttentionMovement }

    /// After switching.
    var inWords: String { self == .people ? "Autoframe achtet jetzt zuerst auf Personen." : "Autoframe achtet jetzt auf Bewegung." }
}
