// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// A stored Crop. The centre is a share of the displayed picture, 0 to 1. `s` is the share of the largest Crop that fits.
/// In a Movement `s` may be above 1, at one end or both: an end that was sized by itself while the Zoom Factor is above 1.
public struct KeyCrop: Codable, Hashable, Sendable {
    public var cx: Double
    public var cy: Double
    public var s: Double

    public init(cx: Double, cy: Double, s: Double) {
        self.cx = cx
        self.cy = cy
        self.s = s
    }
}

/// Start and end Key Crop. A still Shot has equal ends. The glossary calls it Path, a name SwiftUI uses already.
public struct CropPath: Codable, Hashable, Sendable {
    public var start: KeyCrop
    public var end: KeyCrop

    public init(start: KeyCrop, end: KeyCrop) {
        self.start = start
        self.end = end
    }

    public init(still crop: KeyCrop) { self.init(start: crop, end: crop) }
}

/// When a Movement goes its way and how. Before and after that the Crop stands still.
///
/// Both frames are stored as the user has set them, on the Timeline. A Shot may get other Cuts later, so they can lie
/// outside of it: `CropFormula.time` says what counts.
public struct MovementTiming: Codable, Hashable, Sendable {
    public enum Curve: String, Codable, Sendable {
        /// A soft start and stop.
        case soft
        /// The same speed all the way.
        case linear

        /// The highest speed on the way, as a multiple of the average one.
        var steepest: Double { self == .soft ? 1.875 : 1 }

        /// Time and way go from 0 to 1.
        func way(at t: Double) -> Double { self == .soft ? t * t * t * (t * (6 * t - 15) + 10) : t }
    }

    /// The last frame that shows the start. Nil: the Movement begins with its Shot, wherever that begins.
    public var first: Int?
    /// The first frame that shows the end. Nil: the Movement ends with its Shot.
    public var last: Int?
    public var curve: Curve

    public init(first: Int? = nil, last: Int? = nil, curve: Curve = .soft) { (self.first, self.last, self.curve) = (first, last, curve) }
}

/// The part of the Source that is visible in one frame, as shares of the displayed picture.
public struct Crop: Hashable, Sendable {
    public var cx: Double
    public var cy: Double
    public var w: Double
    public var h: Double

    public init(cx: Double, cy: Double, w: Double, h: Double) {
        self.cx = cx
        self.cy = cy
        self.w = w
        self.h = h
    }

    static func lerp(_ a: Crop, _ b: Crop, _ t: Double) -> Crop {
        Crop(cx: a.cx + (b.cx - a.cx) * t, cy: a.cy + (b.cy - a.cy) * t, w: a.w + (b.w - a.w) * t, h: a.h + (b.h - a.h) * t)
    }
}

/// The one formula for the Crop, see docs/architecture.md. Names are the ones used there.
public struct CropFormula: Hashable, Sendable {
    /// Size of the largest Crop.
    public let w: Double
    public let h: Double
    public let rate: FrameRate
    /// Highest speed in widths of the Crop per second.
    public let vmax: Double

    /// - Parameter sourceRatio: width to height of the displayed picture, `A`.
    /// - Parameter targetRatio: width to height of the result, `Z`.
    public init(sourceRatio: Double, targetRatio: Double, rate: FrameRate, vmax: Double = 0.5) {
        w = min(1, targetRatio / sourceRatio)
        h = min(1, sourceRatio / targetRatio)
        self.rate = rate
        self.vmax = vmax
    }

    /// A Key Crop with the Zoom Factor, moved into the picture.
    public func effective(_ key: KeyCrop, zoom: Double) -> Crop {
        let s = min(1, key.s / zoom)
        let (w, h) = (self.w * s, self.h * s)
        return Crop(cx: min(max(key.cx, w / 2), 1 - w / 2), cy: min(max(key.cy, h / 2), 1 - h / 2), w: w, h: h)
    }

    /// The fewest frames a Movement gets, if its Shot has as many: a soft one goes 0.15 widths of the Crop in them, and less
    /// is hardly seen. It does not ask for the curve, so choosing another one never changes a time.
    public var shortest: Int { Int(min(0.15 * 1.875 * rate.framesPerSecond / vmax - 1e-9, 1e9).rounded(.up)) + 1 }

    /// The frames from the start to the end of a Movement, both included. If a Cut has left too little of them in this
    /// Shot, it is the whole Shot.
    public func time(of timing: MovementTiming, in shot: Range<Int>) -> ClosedRange<Int> {
        let whole = shot.lowerBound ... shot.upperBound - 1
        let inside = { (frame: Int) in min(max(frame, whole.lowerBound), whole.upperBound) }
        let (first, last) = (inside(timing.first ?? whole.lowerBound), inside(timing.last ?? whole.upperBound))
        return last - first + 1 >= min(shortest, shot.count) ? first ... last : whole
    }

    /// The two ends as they will be in a Shot with these frames: a movement that is too fast gets shorter from both.
    public func ends(_ framing: Framing, in shot: Range<Int>) -> (start: Crop, end: Crop) {
        let (a, b) = (effective(framing.path.start, zoom: framing.zoom), effective(framing.path.end, zoom: framing.zoom))
        let q = share(a, b, of: time(of: framing.timing, in: shot).count, framing.timing.curve)
        if q == 1 { return (a, b) }
        let m = Crop.lerp(a, b, 0.5)
        return (Crop.lerp(m, a, q), Crop.lerp(m, b, q))
    }

    /// So much of the way between two Crops fits into `n` frames, 0 to 1.
    func share(_ a: Crop, _ b: Crop, of n: Int, _ curve: MovementTiming.Curve) -> Double {
        let (w, h) = (min(a.w, b.w), min(a.h, b.h))
        let d = max(abs(b.cx - a.cx) / w, abs(b.cy - a.cy) / h, abs(b.w - a.w) / w)
        return d == 0 ? 1 : min(1, vmax * Double(n - 1) / rate.framesPerSecond / curve.steepest / d)
    }

    /// The Crop in one frame of the Timeline.
    /// - Parameter shot: the frames of the Shot it belongs to.
    public func crop(_ framing: Framing, at frame: Int, in shot: Range<Int>) -> Crop {
        let (a, b) = ends(framing, in: shot), time = self.time(of: framing.timing, in: shot)
        let k = min(max(frame, time.lowerBound), time.upperBound) - time.lowerBound
        let t = time.count > 1 ? Double(k) / Double(time.count - 1) : 0
        return Crop.lerp(a, b, framing.timing.curve.way(at: t))
    }
}
