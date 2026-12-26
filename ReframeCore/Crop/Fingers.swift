// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// What the fingers on the picture mean. One finger moves, two zoom. One alone can zoom too: tap twice, hold and drag.
/// Places are in points of the screen, times in seconds.
public struct Fingers: Sendable {
    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }

        fileprivate func distance(to other: Point) -> Double { ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot() }
    }

    /// Everything since the first finger came down, first moved and then zoomed.
    public struct Way: Equatable, Sendable {
        public var x = 0.0
        public var y = 0.0
        public var scale = 1.0
    }

    public enum End: Equatable, Sendable {
        /// The last finger of a gesture that did something.
        case ofGesture
        /// Also the first of two taps: nobody waits for the second.
        case tapped
        case tappedTwice
    }

    private enum Kind { case drag, thumb, pinch }

    /// A finger that trembles does not move anything yet.
    private static let slack = 5.0
    /// So much further down is e times the zoom.
    private static let thumbLength = 160.0
    private static let tapTime = 0.32
    private static let tapDistance = 40.0

    private var places: [(id: Int, at: Point)] = []
    private var kind = Kind.drag
    private var start = Point(x: 0, y: 0)
    private var distance = 1.0
    /// What was done before two fingers began to zoom.
    private var before = Way()
    private var tap: (at: Point, time: Double)?

    public private(set) var way = Way()
    /// The gesture does something.
    public private(set) var isActive = false
    public var isZooming: Bool { isActive && kind != .drag }
    public var isDown: Bool { !places.isEmpty }

    public init() {}

    /// A third finger does not count.
    public mutating func down(_ id: Int, at point: Point, time: Double) {
        guard places.count < 2 else { return }
        places.append((id, point))
        if places.count == 2 {
            (kind, isActive, before) = (.pinch, true, way)
            distance = max(1, places[0].at.distance(to: places[1].at))
        } else if !isActive {
            let isSecond = tap.map { time - $0.time < Self.tapTime && $0.at.distance(to: point) < Self.tapDistance } ?? false
            (kind, start, way, before) = (isSecond ? .thumb : .drag, point, Way(), Way())
        }
    }

    /// Nil as long as the gesture does nothing, or nothing new.
    public mutating func move(_ id: Int, to point: Point) -> Way? {
        guard let index = places.firstIndex(where: { $0.id == id }) else { return nil }
        places[index].at = point
        let (x, y) = (point.x - start.x, point.y - start.y)
        switch kind {
        case .pinch:
            // The one that is left over after zooming does nothing.
            guard places.count == 2 else { return nil }
            way.scale = before.scale * places[0].at.distance(to: places[1].at) / distance
        case .thumb:
            guard isActive || abs(y) >= Self.slack else { return nil }
            way.scale = exp(y / Self.thumbLength)
        case .drag:
            guard isActive || start.distance(to: point) >= Self.slack else { return nil }
            (way.x, way.y) = (x, y)
        }
        isActive = true
        return way
    }

    /// Nil as long as there are other fingers.
    public mutating func up(_ id: Int, time: Double) -> End? {
        guard let index = places.firstIndex(where: { $0.id == id }) else { return nil }
        let last = places.remove(at: index)
        guard places.isEmpty else { return nil }
        defer { isActive = false }
        if isActive {
            tap = nil
            return .ofGesture
        }
        if kind == .thumb {
            tap = nil
            return .tappedTwice
        }
        tap = (last.at, time)
        return .tapped
    }
}

extension Crop {
    /// Whether a finger that sets out like this on one of many pictures in a list is meant for the list: it goes up or
    /// down, and the Crop has no room there.
    /// - Parameter x: where the picture is dragged. Only the direction counts.
    public func leavesToList(draggingPictureX x: Double, y: Double) -> Bool {
        abs(y) > abs(x) && (y > 0 ? cy - h / 2 : 1 - cy - h / 2) < 1e-6
    }

    /// Whether a drag from `start` to this Crop wanted to go clearly further than the picture does. Only the direction
    /// the finger mainly goes in counts: a Crop as high as the picture never moves up or down.
    /// - Parameter x: how far it should have gone, as a share of the displayed picture.
    public func isHeldBack(from start: Crop, x: Double, y: Double) -> Bool {
        let (across, down) = (x / start.w, y / start.h)
        let rest = abs(across) >= abs(down) ? across - (cx - start.cx) / start.w : down - (cy - start.cy) / start.h
        return abs(rest) > 0.03
    }
}
