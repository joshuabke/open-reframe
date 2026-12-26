// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// A short message that goes away by itself, a longer one later. An open Project has one for all its screens.
@MainActor @Observable
final class Notice {
    private(set) var text: String?
    @ObservationIgnored private var fading: Task<Void, Never>?

    func say(_ text: String) {
        self.text = text
        AccessibilityNotification.Announcement(text).post()
        fading?.cancel()
        fading = Task {
            try? await Task.sleep(for: .seconds(max(2.4, Double(text.count) / 16)))
            if !Task.isCancelled { self.text = nil }
        }
    }
}

struct NoticeLabel: View {
    let text: String

    var body: some View {
        Text(verbatim: text).lettering(.message).multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .foregroundStyle(.ground)
            .background(.text, in: .rect(cornerRadius: 12))
            .padding(.horizontal, 14)
            .allowsHitTesting(false)
    }
}

/// In the editor, on top of the picture: something that lasts, and what can be done about it. In large text that is below the
/// words, because beside them there is no room for it.
struct ActionMessage<Words: View>: View {
    let name: LocalizedStringKey
    /// For VoiceOver, if the name alone does not say what it is about.
    var spokenName: LocalizedStringKey?
    let action: () -> Void
    @ViewBuilder let words: Words
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isBelow = typeSize > .xLarge
        let layout = isBelow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            words.fixedSize(horizontal: false, vertical: true).padding(.top, isBelow ? 6 : 3).padding(.bottom, isBelow ? 0 : 3)
            Button(action: action) {
                Text(name).underline(true, color: .overPicture.opacity(0.5))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.leading, isBelow ? 0 : 8)
                    .padding(.trailing, 8)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.tap)
            .accessibilityLabel(spokenName ?? name)
        }
        .lettering(.message)
        .padding(.leading, 12).padding(.trailing, 4)
        .foregroundStyle(.overPicture)
        .background(.message, in: .rect(cornerRadius: 10))
        .padding(.horizontal, 14)
    }
}
