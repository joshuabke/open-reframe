// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreMedia

/// Frames per second as a fraction, so that 29.97 is exactly 30000/1001.
public struct FrameRate: Hashable, Sendable, CustomStringConvertible {
    public let numerator: Int32
    public let denominator: Int32

    public init(_ numerator: Int32, _ denominator: Int32 = 1) {
        precondition(numerator > 0 && denominator > 0)
        self.numerator = numerator
        self.denominator = denominator
    }

    public static let standard: [FrameRate] = [
        FrameRate(24000, 1001), FrameRate(24), FrameRate(25), FrameRate(30000, 1001), FrameRate(30), FrameRate(48),
        FrameRate(50), FrameRate(60000, 1001), FrameRate(60), FrameRate(100), FrameRate(120_000, 1001), FrameRate(120),
    ]

    public var framesPerSecond: Double { Double(numerator) / Double(denominator) }

    public var description: String { denominator == 1 ? "\(numerator)" : "\(numerator)/\(denominator)" }
}

/// Stored as text, "30000/1001" or "25".
extension FrameRate: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let parts = try container.decode(String.self).split(separator: "/", omittingEmptySubsequences: false).map { Int32($0) ?? 0 }
        guard (1 ... 2).contains(parts.count), parts.allSatisfy({ $0 > 0 }) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a frame rate")
        }
        self.init(parts[0], parts.count == 2 ? parts[1] : 1)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// The choice of the one constant rate, see "One Timeline" in docs/architecture.md. All sums are exact.
struct RateChoice: Equatable {
    var rate: FrameRate
    /// Every picture sits on its own frame. Otherwise the Source is variable.
    var isConstant: Bool

    /// - Parameter starts: when the pictures start, ascending, in ticks of `timescale`.
    /// - Parameter single: how long the picture lasts, if there is only one.
    init(starts: [Int64], single: Int64, timescale: Int32) {
        // Ticks per frame as the fraction `run` / `frames`.
        var (run, frames) = (Int128(max(1, single)), Int128(1))
        if starts.count > 1 { (run, frames) = Self.line(starts) }
        let line = Double(timescale) * Double(frames) / Double(run)

        let distance = { (rate: FrameRate) in abs(rate.framesPerSecond / line - 1) }
        let closest = FrameRate.standard.sorted { distance($0) < distance($1) }
        let fits = { (rate: FrameRate) in Self.fits(rate, starts, timescale) }
        // 2 %: half of 23.976 would fit into it as well, with every other frame a repeated one. Within them the
        // neighbour gets its turn too, because a frame miscounted in a long gap bends the line a little.
        if let rate = closest.first(where: { distance($0) < 0.02 && fits($0) }) {
            self.init(rate: rate, isConstant: true)
        } else if let own = Self.simplest(Int128(timescale) * frames, run, where: fits) {
            self.init(rate: own, isConstant: true)
        } else {
            self.init(rate: closest[0], isConstant: false)
        }
    }

    private init(rate: FrameRate, isConstant: Bool) {
        self.rate = rate
        self.isConstant = isConstant
    }

    /// Slope of the line through all time stamps (least squares). A gap counts as the pictures missing in it.
    private static func line(_ starts: [Int64]) -> (run: Int128, frames: Int128) {
        let steps = zip(starts.dropFirst(), starts).map { $0 - $1 }
        let median = max(1, steps.sorted()[steps.count / 2])
        // The mean of the steps without a gap. The median is a whole tick, and in a gap of 60 pictures its rounding
        // adds up to a picture too many or too few.
        let simple = steps.filter { 2 * $0 >= median && 2 * $0 <= 3 * median }
        let (length, simpleCount) = (Int128(max(1, simple.reduce(0, +))), Int128(max(1, simple.count)))
        var n: Int128 = 0
        var (sumN, sumT, sumNN, sumNT) = (Int128(0), Int128(0), Int128(0), Int128(0))
        for index in 1 ..< starts.count {
            n += max(1, (2 * Int128(steps[index - 1]) * simpleCount + length) / (2 * length))
            let t = Int128(starts[index] - starts[0])
            sumN += n
            sumT += t
            sumNN += n * n
            sumNT += n * t
        }
        let count = Int128(starts.count)
        return (max(1, count * sumNT - sumN * sumT), count * sumNN - sumN * sumN)
    }

    /// Every picture has a frame of its own, at most one tick away from it.
    private static func fits(_ rate: FrameRate, _ starts: [Int64], _ timescale: Int32) -> Bool {
        let (perTick, perFrame) = (Int128(rate.numerator), Int128(timescale) * Int128(rate.denominator))
        var last: Int128 = -1
        for start in starts {
            let position = Int128(start - starts[0]) * perTick
            let frame = floorDivide(2 * position + perFrame, 2 * perFrame)
            guard frame > last, abs(position - frame * perFrame) <= perTick else { return false }
            last = frame
        }
        return true
    }

    /// The first continued fraction of `a` / `b` that passes: 15 rather than 14.9998.
    private static func simplest(_ a: Int128, _ b: Int128, where passes: (FrameRate) -> Bool) -> FrameRate? {
        var (a, b) = (a, b)
        var (n0, d0, n1, d1) = (Int128(0), Int128(1), Int128(1), Int128(0))
        while b > 0 {
            let whole = a / b
            guard whole <= Int128(Int32.max) else { return nil }
            (n0, d0, n1, d1) = (n1, d1, whole * n1 + n0, whole * d1 + d0)
            guard n1 <= Int128(Int32.max), d1 <= Int128(Int32.max) else { return nil }
            if n1 > 0 {
                let rate = FrameRate(Int32(n1), Int32(d1))
                if passes(rate) { return rate }
            }
            (a, b) = (b, a % b)
        }
        return nil
    }
}
