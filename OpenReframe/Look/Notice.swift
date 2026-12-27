// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// A short message that goes away by itself, a longer one later. An open Project has one for all its screens.
@MainActor @Observable
final class Notice {
    /// What the user can do about it, right in the message.
    struct Offer {
        let name: LocalizedStringKey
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

    /// The user takes the offer.
    func accept() {
        let offer = offer
        end()
        offer?.action()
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
                Button(action: notice.accept) {
                    Text(offer.name).underline(true, color: .ground.opacity(0.5)).lettering(.message).frame(minHeight: 44)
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

/// In the editor, on top of the picture: something that lasts, and what can be done about it. In large text that is below the
/// words, because beside them there is no room for it.
struct ActionMessage<Words: View>: View {
    let name: LocalizedStringKey
    /// For VoiceOver, if the name alone does not say what it is about.
    var spokenName: LocalizedStringKey?
    /// The name has several words. So it is always below, and may take a second line.
    var isLong = false
    let action: () -> Void
    @ViewBuilder let words: Words
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isBelow = isLong || typeSize > .xLarge
        let layout = isBelow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            words.fixedSize(horizontal: false, vertical: true).padding(.top, isBelow ? 6 : 3).padding(.bottom, isBelow ? 0 : 3)
            Button(action: action) {
                Text(name).underline(true, color: .overPicture.opacity(0.5))
                    .lineLimit(isLong ? nil : 1)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: !isLong, vertical: true)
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
        .padding(.horizontal, 12)
    }
}
