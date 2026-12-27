// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics

/// Why a Movement does not go all the way that is stored.
public enum MovementLimit: Equatable, Sendable {
    /// The Shot has hardly time for any.
    case tooShort
    /// The highest speed.
    case tooFast
    /// The edge of the picture.
    case edge
}

extension Framing {
    /// What a Movement begins with as long as nobody knows a better one: from the present Crop to a smaller one beside it,
    /// so that both can be seen and picked. It goes no further than a Shot of `n` frames has time for.
    public func movement(in n: Int, with formula: CropFormula) -> Framing {
        let start = formula.effective(path.start, zoom: zoom)
        var aim = KeyCrop(cx: start.cx, cy: start.cy, s: max(0.8 * start.w / formula.w, 1 / Self.highestZoom))
        // Where there is more room, and away from the nearer edge.
        if start.w <= start.h { aim.cx += start.cx < 0.5 ? 0.27 : -0.27 } else { aim.cy += start.cy < 0.5 ? 0.27 : -0.27 }
        let end = formula.effective(aim, zoom: 1)
        let crop = Crop.lerp(start, end, formula.share(start, end, of: n, .soft))
        return Framing(path: CropPath(
            start: KeyCrop(cx: start.cx, cy: start.cy, s: path.start.s), end: KeyCrop(cx: crop.cx, cy: crop.cy, s: crop.w / formula.w * zoom)
        ), zoom: zoom)
    }

    /// The other way round, at the same time.
    var reversed: Framing { Framing(path: CropPath(start: path.end, end: path.start), zoom: zoom, timing: timing) }

    /// The Movement starts or ends at this frame. If that leaves less than `CropFormula.shortest` up to the other end, or
    /// that one lies on the wrong side, the other one goes to the edge of the Shot. If even that is too close, this one
    /// stops before it.
    /// - Parameter isOpen: the Shot is still growing. Then its last frame is a place like any other, and the end stays there.
    func timed(_ end: End, at frame: Int, in shot: Range<Int>, isOpen: Bool, with formula: CropFormula) -> Framing {
        let now = formula.time(of: timing, in: shot), shortest = min(formula.shortest, shot.count)
        var result = self
        switch end {
        case .start:
            let first = min(max(frame, shot.lowerBound), shot.upperBound - shortest)
            if first == now.lowerBound { return self }
            let last = now.upperBound - first + 1 >= shortest ? now.upperBound : shot.upperBound - 1
            result.timing.first = first
            // What is stored of the other end may be from before a Cut.
            if formula.time(of: result.timing, in: shot) != first ... last { result.timing.last = nil }
        case .end:
            let last = max(min(frame, shot.upperBound - 1), shot.lowerBound + shortest - 1)
            if last == now.upperBound, !isOpen || timing.last == last { return self }
            let first = last - now.lowerBound + 1 >= shortest ? now.lowerBound : shot.lowerBound
            result.timing.last = last
            if formula.time(of: result.timing, in: shot) != first ... last { result.timing.first = nil }
        }
        return result
    }
}

extension MovementTiming {
    /// For another Shot: as long after its first frame. What goes to the edge of the Shot goes to the edge there too.
    func moved(from one: Range<Int>, to other: Range<Int>, with formula: CropFormula) -> MovementTiming {
        let time = formula.time(of: self, in: one), way = other.lowerBound - one.lowerBound
        return MovementTiming(
            first: time.lowerBound == one.lowerBound ? nil : time.lowerBound + way,
            last: time.upperBound == one.upperBound - 1 ? nil : time.upperBound + way, curve: curve
        )
    }
}

extension ClosedRange<Int> {
    /// The nearer end, if this frame is no further away from it than that and than a quarter of a second. Otherwise the
    /// frame itself: in a long Shot a few points on the bar are seconds, and all of them must be within reach.
    public func snapped(_ frame: Int, within reach: Double, at rate: FrameRate) -> Int {
        let nearer = abs(frame - lowerBound) <= abs(frame - upperBound) ? lowerBound : upperBound
        return Double(abs(frame - nearer)) <= Swift.min(reach, rate.framesPerSecond / 4) ? nearer : frame
    }
}

extension Shot {
    /// Both ends as they will be. In a still Shot they are the same.
    public func ends(with formula: CropFormula) -> (start: Crop, end: Crop) { formula.ends(framing, in: frames) }

    /// The frames from the start to the end of the Movement, both included.
    public func time(with formula: CropFormula) -> ClosedRange<Int> { formula.time(of: framing.timing, in: frames) }

    /// The strongest reason why the Movement does not go all the way. Nil without one, and in every other Mode.
    public func movementLimit(with formula: CropFormula) -> MovementLimit? {
        guard mode == .movement else { return nil }
        if count < formula.shortest { return .tooShort }
        let (path, zoom) = (framing.path, framing.zoom)
        let share = formula.share(formula.effective(path.start, zoom: zoom), formula.effective(path.end, zoom: zoom), of: time(with: formula).count, framing.timing.curve)
        if share < 1 - 1e-9 { return .tooFast }
        let isCut = [path.start, path.end].contains { key in
            let crop = formula.effective(key, zoom: zoom)
            return abs(crop.cx - key.cx) > 0.002 || abs(crop.cy - key.cy) > 0.002
        }
        return isCut ? .edge : nil
    }
}

/// The two boxes of a Movement on the whole picture, in points. What is drawn and what a finger takes hold of are the same.
public struct MovementBoxes: Equatable, Sendable {
    public let start: CGRect
    public let end: CGRect
    /// The grips. They lie in the centres, or a little apart if they would cover each other.
    public let startGrip: CGPoint
    public let endGrip: CGPoint

    /// - Parameter picture: where the whole picture lies.
    public init(_ ends: (start: Crop, end: Crop), on picture: CGRect) {
        (start, end) = (ends.start.place(on: picture), ends.end.place(on: picture))
        var grips = [start, end].map { CGPoint(x: $0.midX, y: $0.midY) }
        if hypot(grips[0].x - grips[1].x, grips[0].y - grips[1].y) < 38 {
            // The one that lies higher goes up.
            let up: Double = grips[0].y <= grips[1].y ? -20 : 20
            (grips[0].y, grips[1].y) = (grips[0].y + up, grips[1].y - up)
        }
        (startGrip, endGrip) = (grips[0], grips[1])
    }

    /// The end that a finger takes hold of. In both boxes at once it is the one with the closer grip.
    public func end(at point: CGPoint) -> Framing.End? {
        let ways = [startGrip, endGrip].map { hypot($0.x - point.x, $0.y - point.y) }
        let nearer = ways[0] <= ways[1] ? Framing.End.start : .end
        switch (start.contains(point), end.contains(point)) {
        case _ where ways.min()! <= 24, (true, true): return nearer
        case (true, false): return .start
        case (false, true): return .end
        case (false, false): return nil
        }
    }
}

extension Crop {
    /// - Parameter picture: where the whole picture lies.
    public func place(on picture: CGRect) -> CGRect {
        CGRect(x: picture.minX + (cx - w / 2) * picture.width, y: picture.minY + (cy - h / 2) * picture.height, width: w * picture.width, height: h * picture.height)
    }
}
