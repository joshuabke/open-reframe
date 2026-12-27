// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Accessibility
import SwiftUI

/// "So geht’s": six cards that show what the app can do, one after the other. By itself it comes only once, see `AppModel`.
struct TutorialScreen: View {
    let close: () -> Void
    @State private var shown = TutorialCard.clip
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize

    private var standsStill: Bool {
        #if DEBUG
        reduceMotion || TestHooks.isTutorialStill
        #else
        reduceMotion
        #endif
    }

    var body: some View {
        GeometryReader { space in
            let isLow = space.size.height < 560
            VStack(spacing: 0) {
                HeaderLine {
                    Spacer(minLength: 0)
                } buttons: {
                    Button(action: close) { Text("Überspringen").lettering(.heading).padding(.horizontal, 14).frame(minHeight: 44) }.buttonStyle(.tap)
                }
                TabView(selection: $shown) {
                    ForEach(TutorialCard.allCases, id: \.self) { card in
                        page(card, isLow: isLow).accessibilityHidden(card != shown).tag(card)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                dots.padding(.top, isLow ? 8 : 12).padding(.bottom, isLow ? 9 : 14)
                Button(next == nil ? "Los geht’s" : "Weiter") { if let next { go(to: next) } else { close() } }
                    .buttonStyle(.wide(.main))
                    .padding(.horizontal, 16)
                    .padding(.bottom, isLow ? 4 : 10)
            }
        }
        .foregroundStyle(.text)
        .background(.ground)
        .accessibilityAction(.escape, close)
        // The finger stays on "Weiter", so what has come is read out from there.
        .onChange(of: shown) {
            var words = AttributedString([place, shown.title, shown.words].compactMap(\.self).joined(separator: ". "))
            words.accessibilitySpeechAnnouncementPriority = .high
            AccessibilityNotification.Announcement(words).post()
        }
    }

    // MARK: From card to card

    private var next: TutorialCard? { TutorialCard(rawValue: shown.rawValue + 1) }

    private func go(to card: TutorialCard) { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { shown = card } }

    private var place: String { "Folie \(shown.rawValue + 1) von \(TutorialCard.allCases.count)" }

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(TutorialCard.allCases, id: \.self) { card in
                Capsule().fill(.text).opacity(card == shown ? 1 : 0.28).frame(width: card == shown ? 20 : 7, height: 7)
            }
        }
        // Small to look at, but large enough for the finger of VoiceOver.
        .contentShape(.accessibility, Rectangle().inset(by: -18.5))
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: place))
        .accessibilityAdjustableAction { way in
            if let card = TutorialCard(rawValue: shown.rawValue + (way == .increment ? 1 : -1)) { go(to: card) }
        }
    }

    // MARK: A card

    /// The drawing takes the room the words leave. With very large text it keeps some, and the card scrolls.
    private func page(_ card: TutorialCard, isLow: Bool) -> some View {
        GeometryReader { space in
            ScrollView {
                VStack(spacing: 0) {
                    drawing(card)
                        .frame(maxWidth: .infinity, minHeight: 260, maxHeight: .infinity)
                        .clipShape(.rect(cornerRadius: 18))
                        .padding(EdgeInsets(top: 2, leading: 16, bottom: 0, trailing: 16))
                        // The words say it, and there is nothing to tap.
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    words(card, isLow: isLow)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: isLow ? 88 : 104, alignment: .topLeading)
                        .padding(EdgeInsets(top: isLow ? 12 : 18, leading: isLow ? 20 : 22, bottom: 0, trailing: isLow ? 20 : 22))
                }
                .frame(minHeight: space.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    @ViewBuilder private func drawing(_ card: TutorialCard) -> some View {
        Group {
            if standsStill {
                card.drawing(at: card.still)
            } else {
                Rounds(duration: card.duration, runs: card == shown && phase == .active, drawing: card.drawing)
            }
        }
        // It is a picture of the app. What grows is the text below it.
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private func words(_ card: TutorialCard, isLow: Bool) -> some View {
        let lettering = card.title == nil ? Lettering.tutorialStart : .tutorialText(isLow: isLow)
        return VStack(alignment: .leading, spacing: isLow ? 4 : 7) {
            VStack(alignment: .leading, spacing: isLow ? 4 : 7) {
                if let title = card.title { Text(verbatim: title).lettering(.tutorialTitle(isLow: isLow)) }
                card.text(lettering, for: typeSize).lettering(lettering)
                    .foregroundStyle(card.title == nil ? .text : .muted)
                    .accessibilityLabel(Text(verbatim: card.words))
            }
            .accessibilityElement(children: .combine)
            // The licence of the pictures asks for it. Here is their first place.
            if card == .clip {
                Text("Bilder: Ausschnitte aus Tears of Steel, (CC) Blender Foundation, mango.blender.org, creativecommons.org/licenses/by/3.0")
                    .lettering(.credit)
                    .foregroundStyle(.muted)
            }
        }
    }
}
