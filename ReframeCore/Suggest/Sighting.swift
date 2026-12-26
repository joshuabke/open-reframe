// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// A part of the displayed picture, as shares of it, from the upper left.
struct Box: Equatable, Sendable {
    var x: ClosedRange<Double>
    var y: ClosedRange<Double>

    init(x: ClosedRange<Double>, y: ClosedRange<Double>) { (self.x, self.y) = (x, y) }

    func contains(x: Double, y: Double) -> Bool { self.x.contains(x) && self.y.contains(y) }

    /// Without what lies outside of the picture.
    var inPicture: Box { Box(x: x.clamped(to: 0 ... 1), y: y.clamped(to: 0 ... 1)) }

    subscript(axis: Axis) -> ClosedRange<Double> { axis == .x ? x : y }
}

enum Axis: Sendable { case x, y }

extension ClosedRange<Double> {
    var middle: Double { (lowerBound + upperBound) / 2 }
    var length: Double { upperBound - lowerBound }
}

/// What was seen in one picture of a Shot.
struct Sighting: Equatable, Sendable {
    struct Face: Equatable, Sendable {
        /// From the eyebrows to the chin.
        var box: Box
        /// Where the face looks: -1 to the left edge of the picture, 0 at the camera, 1 to the right edge.
        var gaze = 0.0
    }

    /// Counted from the start of the Shot.
    var frame: Int
    var faces: [Face] = []
    /// Head and shoulders, or as much as there is of them.
    var people: [Box] = []
    /// Against the picture before, a third of a second ago. Nil in the first one.
    var change: PictureChange?
    /// Against the frame right before, so only what is fast shows. Nil in the first one.
    var quick: PictureChange?
}

/// How a picture differs from the one before, without the movement of the camera.
struct PictureChange: Equatable, Sendable {
    struct Area: Equatable, Sendable {
        /// Row by row.
        var cell: Int
        /// How much of it the other picture does not explain, in brightness levels.
        var strength = 1.0
    }

    /// The picture is divided into this many cells.
    var columns: Int
    var rows: Int
    /// The cells in which something moved.
    var moved: [Area] = []
    /// How far the camera moved the centre of the picture, in widths of the picture.
    var shift = (x: 0.0, y: 0.0)
    /// The same as a mean over centre and corners, so that zooming and turning count as well.
    var travel = 0.0
    /// The two pictures have too little in common to tell the camera from what moves in front of it.
    var isLost = false

    func span(of area: Area, _ axis: Axis) -> ClosedRange<Double> {
        let (index, count) = axis == .x ? (area.cell % columns, columns) : (area.cell / columns, rows)
        return Double(index) / Double(count) ... Double(index + 1) / Double(count)
    }

    static func == (a: Self, b: Self) -> Bool {
        (a.columns, a.rows, a.moved, a.isLost) == (b.columns, b.rows, b.moved, b.isLost) && a.shift == b.shift && a.travel == b.travel
    }
}
