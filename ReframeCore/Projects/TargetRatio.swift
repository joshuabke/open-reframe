// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// Width to height of the result. Any two numbers from 1 to 100; the app calls those that are not in `presets` free.
public struct TargetRatio: Hashable, Sendable, CustomStringConvertible {
    public let width: Int
    public let height: Int

    /// Nil if a side is not from 1 to 100.
    public init?(_ width: Int, _ height: Int) {
        guard Self.sides.contains(width), Self.sides.contains(height) else { return nil }
        (self.width, self.height) = (width, height)
    }

    private init(preset width: Int, _ height: Int) { (self.width, self.height) = (width, height) }

    public static let sides = 1 ... 100
    public static let portrait = TargetRatio(preset: 9, 16)
    public static let presets = [portrait, TargetRatio(preset: 4, 5), TargetRatio(preset: 1, 1), TargetRatio(preset: 16, 9)]

    /// `Z` in the Crop formula.
    public var value: Double { Double(width) / Double(height) }
    public var description: String { "\(width):\(height)" }
}

/// Stored as text, "9:16".
extension TargetRatio: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let parts = try container.decode(String.self).split(separator: ":", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
        guard parts.count == 2, let ratio = TargetRatio(parts[0], parts[1]) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a target ratio")
        }
        self = ratio
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
