// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// The part of a long Source while it is being picked. It always lies in the Source and lasts a second at least.
public struct RangePick: Equatable, Sendable {
    public enum Edge: Sendable { case start, end }

    /// Frames of the whole Source.
    public let length: Int
    public let rate: FrameRate
    public private(set) var range: Range<Int>

    /// - Parameter range: what was picked before. Otherwise it begins with the first minute.
    public init(length: Int, rate: FrameRate, range: Range<Int>? = nil) {
        self.length = length
        self.rate = rate
        let picked = range?.clamped(to: 0 ..< length)
        self.range = picked.flatMap { $0.isEmpty ? nil : $0 } ?? 0 ..< min(length, rate.frames(in: 60))
    }

    /// Whether a Source is so long that the user picks a part first.
    public static func isNeeded(length: Int, rate: FrameRate) -> Bool { length > rate.frames(in: 300) }

    private var shortest: Int { min(length, max(1, rate.frames(in: 1))) }

    /// The other edge stays where it is.
    public mutating func move(_ edge: Edge, to frame: Int) {
        switch edge {
        case .start: range = min(max(frame, 0), range.upperBound - shortest) ..< range.upperBound
        case .end: range = range.lowerBound ..< max(min(frame, length), range.lowerBound + shortest)
        }
    }

    public mutating func step(_ edge: Edge, seconds: Int) {
        let way = rate.frames(in: abs(seconds)) * seconds.signum()
        move(edge, to: (edge == .start ? range.lowerBound : range.upperBound) + way)
    }

    public mutating func takeAll() { range = 0 ..< length }
}

extension FrameRate {
    /// Closest number of frames.
    public func frames(in seconds: Int) -> Int {
        Int((2 * Int64(seconds) * Int64(numerator) + Int64(denominator)) / (2 * Int64(denominator)))
    }

    /// For texts and bars. Positions are compared as frames.
    public func seconds(of frames: Int) -> Double { Double(frames) * Double(denominator) / Double(numerator) }
}
