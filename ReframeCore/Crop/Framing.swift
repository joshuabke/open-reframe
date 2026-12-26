// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// Path and Zoom Factor of one Mode of a Shot, and what the fingers do to them. A gesture always starts from the
/// value it began with, so rounding does not add up, and one that ends where it began gives exactly that value.
public struct Framing: Codable, Hashable, Sendable {
    public var path: CropPath
    public var zoom: Double
    /// Only a Movement has one that is not the default.
    public var timing: MovementTiming

    public init(path: CropPath, zoom: Double = 1, timing: MovementTiming = MovementTiming()) {
        self.path = path
        self.zoom = zoom
        self.timing = timing
    }

    private enum CodingKeys: CodingKey { case path, zoom, timing }

    /// Files from before a Movement had a time do not name one: it goes over the whole Shot, with a soft start and stop.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        path = try values.decode(CropPath.self, forKey: .path)
        zoom = try values.decode(Double.self, forKey: .zoom)
        timing = try values.decodeIfPresent(MovementTiming.self, forKey: .timing) ?? MovementTiming()
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(path, forKey: .path)
        try values.encode(zoom, forKey: .zoom)
        if timing != MovementTiming() { try values.encode(timing, forKey: .timing) }
    }

    public enum End: Sendable { case start, end }

    /// Closest zoom of two fingers.
    public static let highestZoom = 3.0

    /// The zoom on screen: the Zoom Factor or, with one end selected, how far that end is zoomed in.
    public func zoomValue(of selected: End? = nil) -> Double {
        guard let selected else { return zoom }
        return zoom / path[selected].s
    }

    /// Below 1 only as long as both ends still have room.
    public func zoomRange(of selected: End? = nil) -> ClosedRange<Double> {
        (selected == nil ? min(1, path.start.s, path.end.s) : 1) ... Self.highestZoom
    }

    /// Without a selected end only the Zoom Factor changes, the Path stays as it is.
    public func zoomed(to value: Double, of selected: End? = nil) -> Framing {
        if value == zoomValue(of: selected) { return self }
        let range = zoomRange(of: selected)
        var value = min(max(value, range.lowerBound), range.upperBound)
        if abs(value - 1) < 0.035 { value = 1 }
        var result = self
        if let selected { result.path[selected].s = zoom / value } else { result.zoom = value }
        return result
    }

    /// Two fingers, `scale` times as far apart as in the beginning.
    public func pinched(by scale: Double, of selected: End? = nil) -> Framing {
        zoomed(to: zoomValue(of: selected) * scale, of: selected)
    }

    /// Moves both ends or the selected one by a share of the displayed picture. The Path keeps its shape: it stops as
    /// soon as one of the moved ends reaches the edge. A direction without movement keeps its stored centre, even one
    /// beyond the edge.
    public func dragged(x: Double, y: Double, of selected: End? = nil, with formula: CropFormula) -> Framing {
        let moved: [End] = selected.map { [$0] } ?? [.start, .end]
        var (x, y) = (x, y)
        for end in moved {
            let crop = formula.effective(path[end], zoom: zoom)
            x = min(max(x, crop.w / 2 - crop.cx), 1 - crop.w / 2 - crop.cx)
            y = min(max(y, crop.h / 2 - crop.cy), 1 - crop.h / 2 - crop.cy)
        }
        var result = self
        for end in moved {
            // From where the Crop is seen, not from a stored centre beyond the edge: the finger moves it at once.
            let crop = formula.effective(path[end], zoom: zoom)
            if x != 0 { result.path[end].cx = crop.cx + x }
            if y != 0 { result.path[end].cy = crop.cy + y }
        }
        return result
    }
}

extension CropPath {
    public subscript(end: Framing.End) -> KeyCrop {
        get { end == .start ? start : self.end }
        set { if end == .start { start = newValue } else { self.end = newValue } }
    }
}

extension Crop {
    /// What a finger does in the Finished View, where it moves the picture behind the Crop: a shift by shares of the
    /// view becomes a shift of the Crop for `Framing.dragged`. In the Whole View both are the same.
    public func shift(draggingPictureX x: Double, y: Double) -> (x: Double, y: Double) { (-x * w, -y * h) }
}
