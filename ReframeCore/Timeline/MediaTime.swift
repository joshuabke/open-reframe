// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreMedia

/// A point in time or a duration as a whole number of ticks, the way media files store it. `CMTime` that can be saved.
public struct MediaTime: Codable, Hashable, Sendable {
    public var value: Int64
    public var timescale: Int32

    public init(value: Int64, timescale: Int32) {
        self.value = value
        self.timescale = timescale
    }

    public init(_ time: CMTime) {
        self.init(value: time.value, timescale: time.timescale)
    }

    public var cmTime: CMTime { CMTime(value: value, timescale: timescale) }
}

enum TickRounding { case down, nearest, up }

extension CMTime {
    /// This time in ticks of another time base. A half goes up.
    func ticks(_ scale: Int32, _ rounding: TickRounding) -> Int64 {
        let product = Int128(value) * Int128(scale), base = Int128(timescale)
        return switch rounding {
        case .down: Int64(floorDivide(product, base))
        case .nearest: Int64(floorDivide(2 * product + base, 2 * base))
        case .up: Int64(-floorDivide(-product, base))
        }
    }
}

/// Division that rounds towards minus infinity. `b` is positive.
func floorDivide(_ a: Int128, _ b: Int128) -> Int128 {
    let (quotient, remainder) = a.quotientAndRemainder(dividingBy: b)
    return remainder < 0 ? quotient - 1 : quotient
}
