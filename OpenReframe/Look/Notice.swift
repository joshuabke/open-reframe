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
        .padding(EdgeInsets(top: 9, leading: Look.messageMargin, bottom: notice.offer == nil ? 9 : 0, trailing: Look.messageMargin))
        .foregroundStyle(.ground)
        .background(.text, in: .rect(cornerRadius: 12))
        .padding(.horizontal, Look.messageMargin)
        .allowsHitTesting(notice.offer != nil)
    }
}

/// Words on top of pictures.
struct MessageBubble<Words: View>: View {
    @ViewBuilder let words: Words

    var body: some View {
        HStack(spacing: 8) { words }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, Look.messageMargin).padding(.vertical, 7)
            .modifier(MessageLook())
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
    }
}

private struct MessageLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .lettering(.message)
            .foregroundStyle(.overPicture)
            .background(.message, in: .rect(cornerRadius: 10))
            .padding(.horizontal, Look.messageMargin)
    }
}

/// On top of pictures: something that lasts, and what can be done about it. In large text that is below the words, because
/// beside them there is no room for it.
struct ActionMessage<Words: View>: View {
    let name: LocalizedStringKey
    /// For VoiceOver, if the name alone does not say what it is about.
    var spokenName: LocalizedStringKey?
    /// The name has several words. So it is always below, and may take a second line.
    var isLong = false
    /// As wide as the screen, whatever it says.
    var isWide = false
    let action: () -> Void
    @ViewBuilder let words: Words
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isBelow = isLong || typeSize > .xLarge
        let layout = isBelow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            words.fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: isWide ? .infinity : nil, alignment: .leading)
                .padding(EdgeInsets(top: isBelow ? 6 : 3, leading: Look.messageMargin, bottom: isBelow ? 0 : 3, trailing: isBelow ? Look.messageMargin : 0))
            Button(action: action) {
                Text(name).underline(true, color: .overPicture.opacity(0.5))
                    .lineLimit(isLong ? nil : 1)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: !isLong, vertical: true)
                    .padding(.leading, isBelow ? Look.messageMargin : 8)
                    .padding(.trailing, Look.messageMargin)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.tap)
            .accessibilityLabel(spokenName ?? name)
        }
        .modifier(MessageLook())
    }
}
