// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// The colours of the mockups, in dark and light. No other place in the app names a colour.
extension ShapeStyle where Self == Color {
    /// Behind everything.
    static var ground: Color { Color(dark: 0x0A0D14, light: 0xE9EBEF) }
    /// Cards.
    static var panel: Color { Color(dark: 0x151923, light: 0xF8F9FB) }
    /// Buttons, empty pictures, the track of a bar.
    static var raised: Color { Color(dark: 0x262C3B, light: 0xD8DCE4) }
    static var line: Color { Color(dark: 0xBED0FF, light: 0x0A1428).opacity(0.15) }
    static var text: Color { Color(dark: 0xF3F5F9, light: 0x141821) }
    static var muted: Color { Color(dark: 0xA2ABBB, light: 0x555C69) }
    /// The main button, a selection, progress.
    static var strong: Color { Color(dark: 0xFFFFFF, light: 0x141821) }
    static var onStrong: Color { Color(dark: 0x0A0D14, light: 0xFFFFFF) }
    /// On top of pictures the colours are the same in dark and light.
    static var overPicture: Color { Color(dark: 0xFFFFFF, light: 0xFFFFFF) }
    /// Around what is picked in a picture, and signs on it.
    static var frame: Color { Color(dark: 0xFFFFFF, light: 0xFFFFFF) }
    static var onFrame: Color { Color(dark: 0x0A0D14, light: 0x0A0D14) }
    /// The two ends of a Movement.
    static var movementStart: Color { Color(dark: 0x3DDC84, light: 0x3DDC84) }
    static var movementEnd: Color { Color(dark: 0xFF6B60, light: 0xFF6B60) }
    /// The name on a clip in the tutorial, as in programs for editing.
    static var clip: Color { Color(dark: 0x3F6FA8, light: 0x3F6FA8) }
    static var stage: Color { Color(dark: 0x000000, light: 0x000000) }
    /// Behind a message on top of a picture.
    static var message: Color { Color(dark: 0x141A26, light: 0x141A26).opacity(0.88) }
    /// What cannot be brought back.
    static var danger: Color { Color(dark: 0xFF8A7A, light: 0xB3261E) }
}

extension Color {
    fileprivate init(dark: UInt32, light: UInt32) {
        self.init(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .light ? light : dark
            let part = { (shift: UInt32) in CGFloat(value >> shift & 0xFF) / 255 }
            return UIColor(red: part(16), green: part(8), blue: part(0), alpha: 1)
        })
    }
}
