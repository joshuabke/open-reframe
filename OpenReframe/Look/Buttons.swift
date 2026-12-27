// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// The wide buttons at the bottom of a page.
struct WideButtonStyle: ButtonStyle {
    enum Kind { case main, plain, quiet, danger }

    private var isQuiet: Bool { kind == .quiet || kind == .danger }

    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) { configuration.label }
            .multilineTextAlignment(.center)
            .lettering(isQuiet ? .quietButton : .button)
            .padding(.horizontal, isQuiet ? 6 : 20)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: isQuiet ? 46 : 54)
            .foregroundStyle(kind == .main ? .onStrong : kind == .danger ? .danger : .text)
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

/// A line of a sheet with a switch at its end.
struct LineToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 14) {
                configuration.label
                Capsule().fill(configuration.isOn ? .strong : .raised).frame(width: 50, height: 30)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? .onStrong : .text).padding(3)
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isOn)
            }
        }
        .buttonStyle(.tap)
    }
}

extension ToggleStyle where Self == LineToggleStyle {
    static var line: LineToggleStyle { LineToggleStyle() }
}

/// Sizes that several screens share.
enum Look {
    /// Corners of buttons and cards.
    static let radius: CGFloat = 14
    /// Between the edge of the screen and the content.
    static let margin: CGFloat = 20
    /// Of every message: around it, and in it beside the words.
    static let messageMargin: CGFloat = 12
}
