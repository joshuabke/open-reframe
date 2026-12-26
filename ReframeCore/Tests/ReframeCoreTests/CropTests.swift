// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Testing
@testable import ReframeCore

struct Case: Sendable, CustomTestStringConvertible {
    var testDescription: String
    var formula: CropFormula
    var path: CropPath
    var zoom: Double
    var k: Int
    var n: Int
    var expected: Crop

    init(_ name: String, _ source: Double, _ target: Double, _ start: [Double], _ end: [Double], zoom: Double, rate: Int32, vmax: Double, at k: Int, of n: Int, _ expected: [Double]) {
        testDescription = name
        formula = CropFormula(sourceRatio: source, targetRatio: target, rate: FrameRate(rate), vmax: vmax)
        path = CropPath(start: KeyCrop(cx: start[0], cy: start[1], s: start[2]), end: KeyCrop(cx: end[0], cy: end[1], s: end[2]))
        (self.zoom, self.k, self.n) = (zoom, k, n)
        self.expected = Crop(cx: expected[0], cy: expected[1], w: expected[2], h: expected[3])
    }
}

/// A soft Movement over all of `n` frames.
extension CropFormula {
    func crop(_ path: CropPath, zoom: Double, at k: Int, of n: Int) -> Crop { crop(Framing(path: path, zoom: zoom), at: k, in: 0 ..< n) }
    func ends(_ path: CropPath, zoom: Double, of n: Int) -> (start: Crop, end: Crop) { ends(Framing(path: path, zoom: zoom), in: 0 ..< n) }
}

func isClose(_ a: Crop, _ b: Crop, _ tolerance: Double = 1e-10) -> Bool {
    zip([a.cx, a.cy, a.w, a.h], [b.cx, b.cy, b.w, b.h]).allSatisfy { abs($0 - $1) < tolerance }
}

struct CropTests {
    /// Source ratio, target ratio, start and end as centre and size, then the Crop as centre, width and height.
    /// The expected values come from a second program, written from docs/architecture.md alone.
    static let cases = [
        Case("still, largest", 16.0 / 9, 9.0 / 16, [0.5, 0.5, 1], [0.5, 0.5, 1], zoom: 1, rate: 24, vmax: 0.5, at: 0, of: 100, [0.5, 0.5, 0.31640625, 1.0]),
        Case("still, centre beyond the left edge", 16.0 / 9, 9.0 / 16, [0.02, 0.5, 1], [0.02, 0.5, 1], zoom: 1, rate: 24, vmax: 0.5, at: 7, of: 100, [0.158203125, 0.5, 0.31640625, 1.0]),
        Case("still, zoomed in", 16.0 / 9, 9.0 / 16, [0.3, 0.2, 1], [0.3, 0.2, 1], zoom: 2, rate: 24, vmax: 0.5, at: 99, of: 100, [0.3, 0.25, 0.158203125, 0.5]),
        Case("still, zoomed out until the largest Crop", 16.0 / 9, 9.0 / 16, [0.3, 0.2, 0.5], [0.3, 0.2, 0.5], zoom: 0.4, rate: 24, vmax: 0.5, at: 3, of: 100, [0.3, 0.5, 0.31640625, 1.0]),
        Case("portrait to landscape", 9.0 / 16, 16.0 / 9, [0.4, 0.05, 0.8], [0.4, 0.05, 0.8], zoom: 1.25, rate: 30, vmax: 0.5, at: 0, of: 10, [0.4, 0.10125, 0.64, 0.2025]),
        Case("open gate to 4:5", 1.5, 0.8, [0.9, 0.5, 0.9], [0.9, 0.5, 0.9], zoom: 1, rate: 24, vmax: 0.5, at: 0, of: 10, [0.76, 0.5, 0.48, 0.9]),
        Case("same ratio", 16.0 / 9, 16.0 / 9, [0.7, 0.4, 1], [0.7, 0.4, 1], zoom: 1.5, rate: 25, vmax: 0.5, at: 0, of: 1, [0.666666666667, 0.4, 0.666666666667, 0.666666666667]),
        Case("movement, first frame", 16.0 / 9, 9.0 / 16, [0.3, 0.5, 0.9], [0.7, 0.45, 0.7], zoom: 1, rate: 24, vmax: 0.5, at: 0, of: 240, [0.3, 0.5, 0.284765625, 0.9]),
        Case("movement, a quarter", 16.0 / 9, 9.0 / 16, [0.3, 0.5, 0.9], [0.7, 0.45, 0.7], zoom: 1, rate: 24, vmax: 0.5, at: 60, of: 241, [0.34140625, 0.49482421875, 0.278215026855, 0.879296875]),
        Case("movement, middle", 16.0 / 9, 9.0 / 16, [0.3, 0.5, 0.9], [0.7, 0.45, 0.7], zoom: 1, rate: 24, vmax: 0.5, at: 120, of: 241, [0.5, 0.475, 0.253125, 0.8]),
        Case("movement, last frame", 16.0 / 9, 9.0 / 16, [0.3, 0.5, 0.9], [0.7, 0.45, 0.7], zoom: 1, rate: 24, vmax: 0.5, at: 240, of: 241, [0.7, 0.45, 0.221484375, 0.7]),
        Case("movement at the edge", 16.0 / 9, 9.0 / 16, [0, 0, 1], [1, 1, 0.5], zoom: 1, rate: 25, vmax: 0.5, at: 30, of: 1001, [0.158399897187, 0.50006449895, 0.316365434258, 0.9998710021]),
        Case("too fast, first frame", 16.0 / 9, 9.0 / 16, [0.2, 0.5, 0.8], [0.8, 0.5, 0.8], zoom: 1, rate: 24, vmax: 0.5, at: 0, of: 25, [0.46625, 0.5, 0.253125, 0.8]),
        Case("too fast, last frame", 16.0 / 9, 9.0 / 16, [0.2, 0.5, 0.8], [0.8, 0.5, 0.8], zoom: 1, rate: 24, vmax: 0.5, at: 24, of: 25, [0.53375, 0.5, 0.253125, 0.8]),
        Case("too fast, up and down", 16.0 / 9, 1.0, [0.5, 0.1, 0.3], [0.5, 0.9, 0.3], zoom: 1, rate: 24, vmax: 0.5, at: 0, of: 49, [0.5, 0.42, 0.16875, 0.3]),
        Case("too fast, zoom only", 16.0 / 9, 9.0 / 16, [0.5, 0.5, 1], [0.5, 0.5, 0.25], zoom: 1, rate: 24, vmax: 0.5, at: 0, of: 25, [0.5, 0.5, 0.20830078125, 0.658333333333]),
        Case("another highest speed", 16.0 / 9, 9.0 / 16, [0.2, 0.5, 0.8], [0.8, 0.5, 0.8], zoom: 1, rate: 24, vmax: 1.5, at: 0, of: 25, [0.39875, 0.5, 0.253125, 0.8]),
        Case("too fast, 120 frames per second", 16.0 / 9, 9.0 / 16, [0.2, 0.5, 0.8], [0.8, 0.5, 0.8], zoom: 1, rate: 120, vmax: 0.5, at: 0, of: 121, [0.46625, 0.5, 0.253125, 0.8]),
        Case("movement of one frame", 16.0 / 9, 9.0 / 16, [0.2, 0.5, 0.8], [0.8, 0.5, 0.4], zoom: 1, rate: 24, vmax: 0.5, at: 0, of: 1, [0.5, 0.5, 0.18984375, 0.6]),
        Case("one end wider than the Zoom Factor", 16.0 / 9, 9.0 / 16, [0.5, 0.5, 2], [0.5, 0.5, 1], zoom: 2, rate: 24, vmax: 0.5, at: 0, of: 2401, [0.5, 0.5, 0.31640625, 1.0]),
    ]

    @Test(arguments: cases) func table(_ row: Case) {
        let crop = row.formula.crop(row.path, zoom: row.zoom, at: row.k, of: row.n)
        #expect(isClose(crop, row.expected), "\(crop)")
    }

    /// When a Movement starts and ends, in frames of its Shot, and how.
    struct Timed: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var frame: Int
        var first: Int?
        var last: Int?
        var curve: MovementTiming.Curve
        var isFar = false
        var expected: [Double]
    }

    /// A Shot of 241 frames, 24 a second, that begins at frame 1000. The expected values come from the second program too.
    static let timed = [
        Timed(testDescription: "before the start", frame: 20, first: 30, last: 200, curve: .soft, expected: [0.3, 0.5, 0.284765625, 0.9]),
        Timed(testDescription: "a quarter of its time", frame: 75, first: 30, last: 210, curve: .soft, expected: [0.34140625, 0.49482421875, 0.278215026855, 0.879296875]),
        Timed(testDescription: "after the end", frame: 240, first: 30, last: 200, curve: .soft, expected: [0.7, 0.45, 0.221484375, 0.7]),
        Timed(testDescription: "linear, a quarter", frame: 75, first: 30, last: 210, curve: .linear, expected: [0.4, 0.4875, 0.2689453125, 0.85]),
        Timed(testDescription: "linear, too fast", frame: 0, first: nil, last: 24, curve: .linear, isFar: true, expected: [0.43671875, 0.5, 0.253125, 0.8]),
        Timed(testDescription: "soft, too fast in its time", frame: 30, first: 30, last: 54, curve: .soft, isFar: true, expected: [0.46625, 0.5, 0.253125, 0.8]),
        Timed(testDescription: "too short to count", frame: 60, first: 100, last: 113, curve: .soft, expected: [0.34140625, 0.49482421875, 0.278215026855, 0.879296875]),
        Timed(testDescription: "the shortest", frame: 100, first: 100, last: 114, curve: .soft, expected: [0.4827734375, 0.477153320312, 0.255850296021, 0.80861328125]),
        Timed(testDescription: "from before the Shot", frame: 5, first: -40, last: 120, curve: .soft, expected: [0.35254424413, 0.493431969484, 0.276452961378, 0.873727877935]),
        Timed(testDescription: "in another Shot", frame: 60, first: 400, last: 500, curve: .linear, expected: [0.4, 0.4875, 0.2689453125, 0.85]),
    ]

    @Test(arguments: timed) func timing(_ row: Timed) {
        let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: 9.0 / 16, rate: FrameRate(24))
        let path = row.isFar ? CropPath(start: KeyCrop(cx: 0.2, cy: 0.5, s: 0.8), end: KeyCrop(cx: 0.8, cy: 0.5, s: 0.8))
            : CropPath(start: KeyCrop(cx: 0.3, cy: 0.5, s: 0.9), end: KeyCrop(cx: 0.7, cy: 0.45, s: 0.7))
        let timing = MovementTiming(first: row.first.map { 1000 + $0 }, last: row.last.map { 1000 + $0 }, curve: row.curve)
        let crop = formula.crop(Framing(path: path, timing: timing), at: 1000 + row.frame, in: 1000 ..< 1241)
        #expect(isClose(crop, Crop(cx: row.expected[0], cy: row.expected[1], w: row.expected[2], h: row.expected[3])), "\(crop)")
    }

    let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: 9.0 / 16, rate: FrameRate(25))
    let path = CropPath(start: KeyCrop(cx: 0.05, cy: 0.9, s: 1), end: KeyCrop(cx: 0.95, cy: 0.1, s: 0.3))

    @Test func everyCropIsInsideThePicture() {
        for zoom in [0.3, 0.7, 1, 1.6, 3] {
            for n in [1, 2, 10, 500] {
                for k in 0 ..< n {
                    let crop = formula.crop(path, zoom: zoom, at: k, of: n)
                    #expect(crop.cx - crop.w / 2 > -1e-12 && crop.cx + crop.w / 2 < 1 + 1e-12)
                    #expect(crop.cy - crop.h / 2 > -1e-12 && crop.cy + crop.h / 2 < 1 + 1e-12)
                    // The target ratio in pixels of the displayed picture.
                    #expect(abs(crop.w * 16 / 9 / crop.h - 9.0 / 16) < 1e-12)
                }
            }
        }
    }

    @Test func noFrameIsFasterThanTheHighestSpeed() {
        for n in [2, 25, 60, 400] {
            let (a, b) = formula.ends(path, zoom: 1, of: n)
            let width = min(a.w, b.w)
            for k in 1 ..< n {
                let (before, after) = (formula.crop(path, zoom: 1, at: k - 1, of: n), formula.crop(path, zoom: 1, at: k, of: n))
                #expect(abs(after.cx - before.cx) / width * 25 <= 0.5 + 1e-9)
            }
        }
    }

    @Test func aStillShotStandsStill() {
        let still = CropPath(still: KeyCrop(cx: 0.31, cy: 0.4, s: 0.77))
        #expect(Set((0 ..< 50).map { formula.crop(still, zoom: 1.3, at: $0, of: 50) }).count == 1)
        #expect(formula.crop(still, zoom: 1.3, at: 0, of: 50) == formula.effective(still.start, zoom: 1.3))
    }
}

struct FramingTests {
    let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: 9.0 / 16, rate: FrameRate(25))
    let framing = Framing(path: CropPath(start: KeyCrop(cx: 0.05, cy: 0.5, s: 0.9), end: KeyCrop(cx: 0.7, cy: 0.3, s: 0.6)))

    @Test func zoomThereAndBackGivesTheIdenticalPath() {
        for value in [0.61, 0.9, 1.7, 3] {
            let there = framing.zoomed(to: value)
            #expect(there.path == framing.path)
            #expect(there.zoom == value)
            #expect(there.zoomed(to: 1) == framing)
            #expect(formula.ends(there.zoomed(to: 1).path, zoom: 1, of: 100) == formula.ends(framing.path, zoom: 1, of: 100))
        }
    }

    @Test func zoomHasLimits() {
        #expect(framing.zoomed(to: 0.1).zoom == 0.6)
        #expect(framing.zoomed(to: 9).zoom == 3)
        #expect(framing.zoomed(to: 1.03).zoom == 1)
        #expect(framing.zoomed(to: 1.04).zoom == 1.04)
        #expect(framing.zoomed(to: 0.2, of: .end).path.end.s == 1)
    }

    @Test func aSelectedEndIsZoomedAlone() {
        let zoomed = framing.zoomed(to: 2).zoomed(to: 1.25, of: .start)
        #expect(zoomed.zoom == 2)
        #expect(zoomed.path.end == framing.path.end)
        #expect(zoomed.zoomValue(of: .start) == 1.25)
        #expect(abs(formula.effective(zoomed.path.start, zoom: zoomed.zoom).h - 0.8) < 1e-12)
        // As wide as possible although the Zoom Factor is 2. Afterwards 1 is still the widest for both.
        let widest = zoomed.zoomed(to: 1, of: .start).zoomed(to: 1, of: .end)
        #expect(formula.effective(widest.path.start, zoom: widest.zoom).h == 1)
        #expect(widest.zoomRange().lowerBound == 1)
    }

    @Test func twoFingers() {
        #expect(framing.zoomed(to: 1.5).pinched(by: 1.2).zoom == 1.5 * 1.2)
        #expect(framing.pinched(by: 2).path == framing.path)
        #expect(abs(framing.pinched(by: 0.8, of: .end).zoomValue(of: .end) - 1 / 0.6 * 0.8) < 1e-12)
    }

    @Test func draggingKeepsTheShapeOfThePath() {
        // The stored start lies beyond the edge. It moves from where it is seen: 0.9 * W / 2.
        let edge = 0.9 * formula.w / 2
        let moved = framing.dragged(x: 0.1, y: 0, with: formula)
        #expect(abs(moved.path.start.cx - (edge + 0.1)) < 1e-12)
        #expect(abs(moved.path.end.cx - 0.8) < 1e-12)
        #expect(moved.path.start.s == 0.9 && moved.path.end.s == 0.6 && moved.zoom == 1)
        // Far to the right: the end stops at the edge and the start with it.
        let far = framing.dragged(x: 5, y: 0, with: formula)
        #expect(abs(far.path.end.cx - (1 - 0.6 * formula.w / 2)) < 1e-12)
        #expect(abs((far.path.end.cx - far.path.start.cx) - (0.7 - edge)) < 1e-12)
        // To the left the start is at the edge already.
        #expect(abs(framing.dragged(x: -0.1, y: 0, with: formula).path.end.cx - 0.7) < 1e-12)
    }

    @Test func aGestureWithoutMovementChangesNothing() {
        // The stored start lies beyond the left edge.
        #expect(framing.dragged(x: 0, y: 0, with: formula) == framing)
        #expect(framing.dragged(x: 0, y: 0, of: .start, with: formula) == framing)
        #expect(framing.dragged(x: 0, y: 0.1, with: formula).path.start.cx == framing.path.start.cx)
        // Pushing on against the edge is no movement either.
        #expect(framing.dragged(x: -0.2, y: 0, with: formula) == framing)
        #expect(framing.pinched(by: 1) == framing)
        #expect(framing.zoomed(to: 1.5).pinched(by: 1, of: .start) == framing.zoomed(to: 1.5))
    }

    @Test func draggingOneEnd() {
        let moved = framing.dragged(x: -0.1, y: 5, of: .end, with: formula)
        #expect(moved.path.start == framing.path.start)
        #expect(abs(moved.path.end.cx - 0.6) < 1e-12)
        #expect(abs(moved.path.end.cy - 0.7) < 1e-12)
    }

    /// Up and down scrolls a list of pictures, but only if the picture under the finger cannot go there.
    @Test func aFingerMovesAPictureOrTheList() {
        let high = Crop(cx: 0.4, cy: 0.5, w: 0.3, h: 1)
        #expect(high.leavesToList(draggingPictureX: 0, y: 5) && high.leavesToList(draggingPictureX: 4, y: -5))
        #expect(!high.leavesToList(draggingPictureX: 5, y: 4) && !high.leavesToList(draggingPictureX: -5, y: 0))
        // At the upper edge the picture goes up and not down, and the other way round at the lower one.
        let (top, bottom) = (Crop(cx: 0.5, cy: 0.25, w: 0.2, h: 0.5), Crop(cx: 0.5, cy: 0.75, w: 0.2, h: 0.5))
        #expect(top.leavesToList(draggingPictureX: 0, y: 5) && !top.leavesToList(draggingPictureX: 0, y: -5))
        #expect(!bottom.leavesToList(draggingPictureX: 0, y: 5) && bottom.leavesToList(draggingPictureX: 0, y: -5))
        // Nearly at the edge is at the edge: the formula calculates with fractions.
        #expect(Crop(cx: 0.5, cy: 0.25 + 1e-12, w: 0.2, h: 0.5).leavesToList(draggingPictureX: 0, y: 5))
    }

    @Test func theFingerHoldsThePictureInTheFinishedView() {
        let crop = Crop(cx: 0.5, cy: 0.5, w: 0.3, h: 0.8)
        let shift = crop.shift(draggingPictureX: 0.5, y: -0.25)
        #expect(abs(shift.x + 0.15) < 1e-12 && abs(shift.y - 0.2) < 1e-12)
    }
}
