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
