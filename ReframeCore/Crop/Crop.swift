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

    /// The two ends as they will be in a Shot of `n` frames: a movement that is too fast gets shorter from both.
    public func ends(_ path: CropPath, zoom: Double, of n: Int) -> (start: Crop, end: Crop) {
        let (a, b) = (effective(path.start, zoom: zoom), effective(path.end, zoom: zoom))
        let q = share(a, b, of: n)
        if q == 1 { return (a, b) }
        let m = Crop.lerp(a, b, 0.5)
        return (Crop.lerp(m, a, q), Crop.lerp(m, b, q))
    }

    /// So much of the way between two Crops fits into `n` frames, 0 to 1.
    func share(_ a: Crop, _ b: Crop, of n: Int) -> Double {
        let (w, h) = (min(a.w, b.w), min(a.h, b.h))
        let d = max(abs(b.cx - a.cx) / w, abs(b.cy - a.cy) / h, abs(b.w - a.w) / w)
        return d == 0 ? 1 : min(1, longestWay(in: n) / d)
    }

    /// How far a Movement can go in `n` frames, in widths of the Crop. 1.875 is the steepest point of the curve.
    func longestWay(in n: Int) -> Double { vmax * Double(n - 1) / rate.framesPerSecond / 1.875 }

    /// The Crop in frame `k` of the `n` frames of a Shot.
    public func crop(_ path: CropPath, zoom: Double, at k: Int, of n: Int) -> Crop {
        let (a, b) = ends(path, zoom: zoom, of: n)
        let t = n > 1 ? Double(k) / Double(n - 1) : 0
        return Crop.lerp(a, b, t * t * t * (t * (6 * t - 15) + 10))
    }
}
