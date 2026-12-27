// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// What was done last, and the way back. It stays until something else is done: with nothing picked there is no undo in the header.
struct LastingMessage: View {
    let overview: Overview
    let message: Overview.Message

    var body: some View {
        switch message {
        case .words(let words): MessageBubble { Text(verbatim: words) }
        case .step(let step, let offer):
            ActionMessage(name: offer == .undo ? "Rückgängig" : "Wiederholen", isWide: true, action: offer == .undo ? overview.undo : overview.redo) {
                if offer == .undo, case .autoframe(let set, let unsure) = step, set > 0, unsure > 0 { autoframe(set, unsure) } else { Text(verbatim: Texts.message(message)) }
            }
        }
    }

    private func autoframe(_ set: Int, _ unsure: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { parts(set, unsure) }
            VStack(alignment: .leading, spacing: 0) { parts(set, unsure) }
        }
    }

    @ViewBuilder private func parts(_ set: Int, _ unsure: Int) -> some View {
        Text(verbatim: Texts.message(.step(.autoframe(set: set, unsure: 0), offer: .undo)) + ",").fixedSize()
        Button(action: overview.showNextUnsure) {
            Text("\(unsure) unsicher").underline(true, color: .overPicture.opacity(0.5)).fixedSize().frame(minHeight: 44)
        }
        .buttonStyle(.tap)
        .accessibilityLabel("\(unsure) unsicher, zum nächsten springen")
    }
}
