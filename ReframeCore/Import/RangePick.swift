// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// The part of a Source while it is being picked. It always lies in the Source and lasts a second at least, or the whole
/// of a Source that is shorter.
public struct RangePick: Equatable, Sendable {
    public enum Edge: Sendable { case start, end }

    /// Frames of the whole Source.
    public let length: Int
    public let rate: FrameRate
    public private(set) var range: Range<Int>

    /// - Parameter range: what was picked before. Otherwise it begins with the whole Source, or with the first minute of
    ///   a long one.
    init(length: Int, rate: FrameRate, range: Range<Int>? = nil) {
        self.length = length
        self.rate = rate
        self.range = 0 ..< length
        let picked = range?.clamped(to: 0 ..< length) ?? 0 ..< 0
        if !picked.isEmpty { self.range = picked } else if isLong { self.range = 0 ..< rate.frames(in: 60) }
    }

    /// Begins with the Range of the Project, once somebody has picked it.
    public init(_ project: Project) {
        let range = project.state == .waitingForRange ? nil : project.range
        self.init(length: project.timeline.length, rate: project.timeline.rate, range: range)
    }

    /// More than five minutes: with a part of it the work is done much sooner.
    public var isLong: Bool { rate.seconds(of: length) > 5 * 60 }
    public var isWhole: Bool { range.count == length }
    /// Otherwise there is nothing to pick.
    public var canBeShorter: Bool { shortest < length }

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

    /// Closest number of seconds, the way back from `frames(in:)`. A second of 14.4 frames is 14 of them, and cut off it
    /// would read as none.
    public func wholeSeconds(of frames: Int) -> Int { Int(seconds(of: frames).rounded()) }

    /// For texts and bars. Positions are compared as frames.
    public func seconds(of frames: Int) -> Double { Double(frames) * Double(denominator) / Double(numerator) }
}
