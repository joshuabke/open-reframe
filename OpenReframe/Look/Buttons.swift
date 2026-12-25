// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// The wide buttons at the bottom of a page.
struct WideButtonStyle: ButtonStyle {
    enum Kind { case main, plain, quiet }

    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) { configuration.label }
            .multilineTextAlignment(.center)
            .lettering(kind == .quiet ? .quietButton : .button)
            .padding(.horizontal, kind == .quiet ? 6 : 20)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: kind == .quiet ? 46 : 54)
            .foregroundStyle(kind == .main ? .onStrong : .text)
            .background(kind == .main ? .strong : kind == .plain ? .raised : .clear, in: .rect(cornerRadius: Look.radius))
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == WideButtonStyle {
    static func wide(_ kind: WideButtonStyle.Kind) -> WideButtonStyle { WideButtonStyle(kind: kind) }
}

/// Everything else that can be tapped: only a sign that it is pressed.
struct TapStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == TapStyle {
    static var tap: TapStyle { TapStyle() }
}

/// Sizes that several screens share.
enum Look {
    /// Corners of buttons and cards.
    static let radius: CGFloat = 14
    /// Between the edge of the screen and the content.
    static let margin: CGFloat = 20
}
