// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// The interface of another app, as it will lie over the finished film there. Only for a look in the editor: it is not
/// part of the Project, the thumbnails or the export.
///
/// All places are in pixels of a film of 1080 by 1920 and stand only here. Where they come from: "Interfaces of other
/// apps" in `docs/architecture.md`. The symbols and texts are our own, nothing is taken from the services but their names.
public enum AppOverlay: String, CaseIterable, Sendable {
    // Kept in the settings by these names.
    case tiktok, instagram, facebook, youtube

    public static let width = 1080.0
    public static let height = 1920.0

    public var name: String {
        switch self {
        case .tiktok: "TikTok"
        case .instagram: "Instagram Reels"
        case .facebook: "Facebook Reels"
        case .youtube: "YouTube Shorts"
        }
    }

    /// These apps are made for films of this shape. Where their interface lies over others is not known.
    public static func isPossible(in ratio: TargetRatio) -> Bool { ratio.value == width / height }

    public enum Symbol: CaseIterable, Sendable {
        case heart, heartFilled, bubble, bubbleFilled, note, bookmark, share, shareFilled, plane, repost, remix, thumb
        case dots, dotsUpright, plus, search, sliders, person, home, film, music
    }

    public enum Tone: Sendable { case white, faint, dark }
    public enum Fill: Sendable { case light, dark, line }

    /// `x` and `y` are always the middle, except for a text that begins at `x`.
    public enum Part: Equatable, Sendable {
        /// `size` is that of the square the symbol is drawn in. The symbol itself takes about three quarters of it.
        case symbol(Symbol, x: Double, y: Double, size: Double)
        case text(String, x: Double, y: Double, size: Double, isBold: Bool = false, isCentred: Bool = false, tone: Tone = .white)
        case box(x: Double, y: Double, width: Double, height: Double, radius: Double, Fill)
    }

    /// From the back to the front.
    public var parts: [Part] {
        switch self {
        case .tiktok: Self.tiktokParts
        case .instagram: Self.instagramParts
        case .facebook: Self.facebookParts
        case .youtube: Self.youtubeParts
        }
    }

    private static func disc(x: Double, y: Double, size: Double, _ fill: Fill = .light) -> Part {
        .box(x: x, y: y, width: size, height: size, radius: size / 2, fill)
    }

    private static func label(_ text: String, x: Double, y: Double, size: Double) -> Part {
        .text(text, x: x, y: y, size: size, isBold: true, isCentred: true)
    }

    private static var tiktokParts: [Part] {
        let x = 963.0
        return [
            .box(x: 106, y: 124, width: 66, height: 48, radius: 10, .line),
            label("LIVE", x: 106, y: 124, size: 24),
            .text("Folge ich", x: 428, y: 120, size: 44, isBold: true, isCentred: true, tone: .faint),
            label("Für dich", x: 668, y: 120, size: 44),
            .box(x: 668, y: 172, width: 64, height: 5, radius: 2.5, .light),
            .symbol(.search, x: 972, y: 122, size: 87),

            disc(x: x, y: 862, size: 134),
            disc(x: x, y: 927, size: 54, .dark),
            .symbol(.plus, x: x, y: 927, size: 50),
            .symbol(.heartFilled, x: x, y: 1057, size: 126), label("12,4 K", x: x, y: 1128, size: 34),
            .symbol(.bubbleFilled, x: x, y: 1241, size: 126), label("318", x: x, y: 1315, size: 34),
            .symbol(.bookmark, x: x, y: 1430, size: 126), label("1.204", x: x, y: 1502, size: 34),
            .symbol(.shareFilled, x: x, y: 1619, size: 126), label("96", x: x, y: 1689, size: 34),
            disc(x: x, y: 1828, size: 120, .dark),
            disc(x: x, y: 1828, size: 58),

            .text("dein.name", x: 62, y: 1664, size: 42, isBold: true),
            .text("Hier steht dein Text, meist zwei", x: 62, y: 1734, size: 39),
            .text("Zeilen lang … mehr", x: 62, y: 1788, size: 39),
            .symbol(.music, x: 82, y: 1861, size: 50), .text("Originalton · dein.name", x: 117, y: 1861, size: 39),
        ]
    }

    private static var instagramParts: [Part] {
        let x = 923.0
        return [
            .symbol(.plus, x: 159, y: 172, size: 70),
            label("Reels", x: 404, y: 172, size: 46),
            .text("Freunde", x: 574, y: 172, size: 46, isBold: true, isCentred: true, tone: .faint),
            disc(x: 711, y: 172, size: 46), disc(x: 748, y: 172, size: 46),
            .symbol(.sliders, x: 920, y: 172, size: 68),

            .symbol(.heart, x: x, y: 1008, size: 81), label("12,4 K", x: x, y: 1067, size: 31),
            .symbol(.bubble, x: x, y: 1164, size: 81), label("318", x: x, y: 1221, size: 31),
            .symbol(.repost, x: x, y: 1318, size: 81), label("204", x: x, y: 1376, size: 31),
            .symbol(.plane, x: x, y: 1474, size: 72), label("96", x: x, y: 1531, size: 31),
            .box(x: x, y: 1631, width: 77, height: 77, radius: 17, .light),

            disc(x: 172, y: 1559, size: 71),
            .text("dein.name", x: 226, y: 1559, size: 34, isBold: true),
            .box(x: 484, y: 1559, width: 144, height: 56, radius: 16, .line),
            label("Folgen", x: 484, y: 1559, size: 31),
            .text("Hier steht dein Text … mehr", x: 135, y: 1647, size: 32),

            .box(x: 549, y: 1709, width: 828, height: 5, radius: 2.5, .light),
            .box(x: 540, y: 1803, width: 766, height: 136, radius: 68, .dark),
            .symbol(.home, x: 241, y: 1803, size: 68), .symbol(.film, x: 390, y: 1803, size: 68), .symbol(.plane, x: 541, y: 1803, size: 68),
            .symbol(.search, x: 690, y: 1803, size: 68), .symbol(.person, x: 839, y: 1803, size: 68),
        ]
    }

    private static var facebookParts: [Part] {
        let x = 967.0
        return [
            .text("Reels", x: 84, y: 179, size: 70, isBold: true),
            .symbol(.search, x: 841, y: 179, size: 82),
            .symbol(.person, x: x, y: 179, size: 78),

            .symbol(.thumb, x: x, y: 1171, size: 82), label("12,4 K", x: x, y: 1233, size: 35),
            .symbol(.bubble, x: x, y: 1340, size: 82), label("318", x: x, y: 1402, size: 35),
            .symbol(.share, x: x, y: 1510, size: 82), label("96", x: x, y: 1573, size: 35),
            .symbol(.plane, x: x, y: 1679, size: 82), label("Senden", x: x, y: 1742, size: 35),
            .symbol(.dots, x: x, y: 1848, size: 68),

            disc(x: 124, y: 1777, size: 83),
            .text("Dein Name · Folgen", x: 187, y: 1777, size: 38, isBold: true),
            .text("Hier steht dein Text … mehr anzeigen", x: 84, y: 1866, size: 38),
        ]
    }

    private static var youtubeParts: [Part] {
        let x = 927.0
        return [
            .symbol(.search, x: 820, y: 199, size: 74),
            .symbol(.dotsUpright, x: 946, y: 199, size: 62),

            .symbol(.heart, x: x, y: 1193, size: 78), label("12,4 K", x: x, y: 1256, size: 30),
            .symbol(.note, x: x, y: 1350, size: 78), label("318", x: x, y: 1412, size: 30),
            .symbol(.share, x: x, y: 1531, size: 78),
            .symbol(.remix, x: x, y: 1664, size: 78), label("Remix", x: x, y: 1727, size: 30),
            .box(x: x, y: 1836, width: 71, height: 71, radius: 14, .light),

            disc(x: 154, y: 1685, size: 84),
            .text("@dein.name", x: 215, y: 1685, size: 30, isBold: true),
            .box(x: 508, y: 1685, width: 195, height: 84, radius: 42, .light),
            .text("Abonnieren", x: 508, y: 1685, size: 30, isBold: true, isCentred: true, tone: .dark),
            .text("Hier steht dein Text", x: 117, y: 1774, size: 36),
            .box(x: 283, y: 1856, width: 346, height: 66, radius: 14, .dark),
            .symbol(.music, x: 146, y: 1856, size: 44), .text("Originalton", x: 180, y: 1856, size: 30),
            .box(x: 540, y: 1917, width: 1080, height: 6, radius: 0, .light),
        ]
    }
}
