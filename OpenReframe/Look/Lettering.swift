// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreText
import SwiftUI

/// One kind of text in the mockups. The sizes are those of the default text size and grow with the user's setting.
struct Lettering {
    var size: CGFloat
    /// 400 to 700.
    var weight: CGFloat = 400
    /// 75 to 100, narrow to normal.
    var width: CGFloat = 100
    /// Distance of two lines, as a multiple of the size.
    var lineHeight: CGFloat = 1.4
    /// As a multiple of the size.
    var tracking: CGFloat = 0
    /// Which of the system's texts it grows with. The large ones grow less.
    var growsLike = UIFont.TextStyle.body

    static var title: Lettering { Lettering(size: 31, weight: 600, width: 90, lineHeight: 1.12, tracking: -0.015, growsLike: .title1) }
    static var heading: Lettering { Lettering(size: 16, weight: 600) }
    static var body: Lettering { Lettering(size: 16) }
    static var small: Lettering { Lettering(size: 14, growsLike: .footnote) }
    static var brand: Lettering { Lettering(size: 17, weight: 600) }
    static var button: Lettering { Lettering(size: 17, weight: 600) }
    static var quietButton: Lettering { Lettering(size: 16, weight: 500) }
    static var choice: Lettering { Lettering(size: 14, weight: 500, growsLike: .footnote) }
    static var choiceRow: Lettering { Lettering(size: 16, weight: 500) }
    static var choiceNote: Lettering { Lettering(size: 13.5, lineHeight: 1.3, growsLike: .footnote) }
    static var chosen: Lettering { Lettering(size: 14, weight: 600, growsLike: .footnote) }
    static var percent: Lettering { Lettering(size: 60, weight: 600, width: 85, lineHeight: 1, tracking: -0.03, growsLike: .largeTitle) }
    static var value: Lettering { Lettering(size: 15, growsLike: .subheadline) }
    static var fieldName: Lettering { Lettering(size: 13, lineHeight: 1.2, growsLike: .footnote) }
    static var fieldValue: Lettering { Lettering(size: 18, weight: 600) }
    static var overPicture: Lettering { Lettering(size: 14, weight: 600, growsLike: .footnote) }
    static var header: Lettering { Lettering(size: 17, weight: 600) }
    static var headerDetail: Lettering { Lettering(size: 14, width: 85, growsLike: .footnote) }
    static var pill: Lettering { Lettering(size: 15, weight: 600, lineHeight: 1.2, growsLike: .subheadline) }
    static var smallButton: Lettering { Lettering(size: 14.5, weight: 600, width: 94, growsLike: .subheadline) }
    static var sheetTitle: Lettering { Lettering(size: 20, weight: 600, growsLike: .title3) }
    static var sheetText: Lettering { Lettering(size: 15, growsLike: .subheadline) }
    static var sheetRow: Lettering { Lettering(size: 16.5, weight: 500) }
    static var message: Lettering { Lettering(size: 14, weight: 500, lineHeight: 1.3, growsLike: .footnote) }
    static var time: Lettering { Lettering(size: 13, weight: 600, width: 85, growsLike: .footnote) }
    static var buttonTime: Lettering { Lettering(size: 12, weight: 600, width: 78, lineHeight: 1.17, growsLike: .caption1) }
    static var cardTitle: Lettering { Lettering(size: 14.5, weight: 600, width: 92) }
    static var mode: Lettering { Lettering(size: 14.5, weight: 500, width: 92, growsLike: .subheadline) }
    static var chosenMode: Lettering { Lettering(size: 14.5, weight: 600, width: 92, growsLike: .subheadline) }
    static var stripNumber: Lettering { Lettering(size: 12.5, weight: 600, width: 80, lineHeight: 1, growsLike: .caption1) }
    static func kind(isOn: Bool, isNarrow: Bool) -> Lettering {
        Lettering(size: isNarrow ? 13.5 : 15, weight: isOn ? 600 : 500, width: isNarrow ? 76 : 92, growsLike: .subheadline)
    }

    static var group: Lettering { Lettering(size: 15.5, weight: 600) }
    static var question: Lettering { Lettering(size: 16.5, weight: 600) }
    static var target: Lettering { Lettering(size: 13, weight: 600, width: 88, lineHeight: 1.2, growsLike: .footnote) }
    static var pictureTag: Lettering { Lettering(size: 12.5, weight: 600, lineHeight: 1, growsLike: .caption1) }
    static var shotNumber: Lettering { Lettering(size: 12, weight: 600, width: 80, lineHeight: 1, growsLike: .caption1) }
    static var shotLength: Lettering { Lettering(size: 12, width: 80, lineHeight: 1, growsLike: .caption1) }

    /// The tutorial. On a low screen less of it is letters.
    static func tutorialTitle(isLow: Bool) -> Lettering { Lettering(size: isLow ? 21 : 25, weight: 600, width: 92, lineHeight: 1.15, tracking: -0.01, growsLike: .title2) }
    static func tutorialText(isLow: Bool) -> Lettering { Lettering(size: isLow ? 15 : 16, lineHeight: 1.38) }
    static var tutorialStart: Lettering { Lettering(size: 17) }
    static var credit: Lettering { Lettering(size: 11, lineHeight: 1.25, growsLike: .caption2) }
    static var callout: Lettering { Lettering(size: 14, weight: 600, lineHeight: 1.2, growsLike: .footnote) }
    static var clipName: Lettering { Lettering(size: 11, weight: 500, lineHeight: 1, growsLike: .caption2) }
    static var timecode: Lettering { Lettering(size: 10.5, weight: 500, width: 85, lineHeight: 1, growsLike: .caption2) }
    static var help: Lettering { Lettering(size: 14.5, weight: 500, growsLike: .subheadline) }

    fileprivate func scaled(for size: DynamicTypeSize) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        return UIFontMetrics(forTextStyle: growsLike).scaledValue(for: self.size, compatibleWith: traits)
    }

    /// For a few words in a text of another kind.
    func font(for size: DynamicTypeSize) -> Font { font(size: scaled(for: size), isBold: false) }

    /// For what is not drawn by SwiftUI.
    @MainActor func uiFont(for size: DynamicTypeSize) -> UIFont { uiFont(size: scaled(for: size), isBold: UIAccessibility.isBoldTextEnabled) }

    /// For what is drawn into a picture and does not grow with the text.
    var fixedFont: UIFont { uiFont(size: size, isBold: false) }

    fileprivate func font(size: CGFloat, isBold: Bool) -> Font { Font(uiFont(size: size, isBold: isBold)) }

    /// Instrument Sans is one file with two axes. All digits are equally wide, so numbers that change do not jump.
    private func uiFont(size: CGFloat, isBold: Bool) -> UIFont {
        let axes: [Int: CGFloat] = [0x7767_6874: min(weight + (isBold ? 100 : 0), 700), 0x7764_7468: width]
        let digits: [[String: Any]] = [[kCTFontOpenTypeFeatureTag as String: "tnum", kCTFontOpenTypeFeatureValue as String: 1]]
        return UIFont(descriptor: UIFontDescriptor(fontAttributes: [
            .name: "InstrumentSans-Regular",
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): axes,
            UIFontDescriptor.AttributeName(rawValue: kCTFontFeatureSettingsAttribute as String): digits,
        ]), size: size)
    }

    /// Height of a line in the font itself, as a multiple of the size.
    fileprivate static let ownLineHeight: CGFloat = 1.22
}

extension View {
    func lettering(_ lettering: Lettering) -> some View { modifier(LetteringModifier(lettering: lettering)) }
}

private struct LetteringModifier: ViewModifier {
    let lettering: Lettering
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var legibility

    func body(content: Content) -> some View {
        let size = lettering.scaled(for: typeSize)
        // As in CSS, half of it goes above and half below each line.
        let extra = (lettering.lineHeight - Lettering.ownLineHeight) * size
        content
            .font(lettering.font(size: size, isBold: legibility == .bold))
            .tracking(lettering.tracking * size)
            .lineSpacing(max(0, extra))
            .padding(.vertical, extra / 2)
    }
}
