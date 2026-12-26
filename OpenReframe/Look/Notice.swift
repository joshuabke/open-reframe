// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// A short message that goes away by itself, a longer one later. An open Project has one for all its screens.
@MainActor @Observable
final class Notice {
    /// What the user can do about it, right in the message.
    struct Offer {
        let name: String
        let action: @MainActor () -> Void
    }

    private(set) var text: String?
    private(set) var offer: Offer?
    @ObservationIgnored private var fading: Task<Void, Never>?

    func say(_ text: String, offer: Offer? = nil) {
        (self.text, self.offer) = (text, offer)
        AccessibilityNotification.Announcement(text).post()
        fading?.cancel()
        // Whoever can answer needs the time to decide and to get there.
        let shortest = offer == nil ? 2.4 : 8
        fading = Task {
            try? await Task.sleep(for: .seconds(max(shortest, Double(text.count) / 16)))
            if !Task.isCancelled { end() }
        }
    }

    func end() {
        fading?.cancel()
        (text, offer) = (nil, nil)
    }
}

struct NoticeLabel: View {
    let notice: Notice
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: text).lettering(.message).multilineTextAlignment(notice.offer == nil ? .center : .leading)
            if let offer = notice.offer {
                Button {
                    notice.end()
                    offer.action()
                } label: {
                    Text(verbatim: offer.name).underline(true, color: .ground.opacity(0.5)).lettering(.message).frame(minHeight: 44)
                }
                .buttonStyle(.tap)
            }
        }
        .padding(EdgeInsets(top: 9, leading: 14, bottom: notice.offer == nil ? 9 : 0, trailing: 14))
        .foregroundStyle(.ground)
        .background(.text, in: .rect(cornerRadius: 12))
        .padding(.horizontal, 14)
        .allowsHitTesting(notice.offer != nil)
    }
}
