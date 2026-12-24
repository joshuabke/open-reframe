// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import simd
import Vision

/// Tells what moves in front of the camera from the movement of the camera itself: it lays the picture before over this
/// one and looks at what does not fit.
struct CameraMovement {
    let before: GrayPicture
    let now: GrayPicture

    /// Pixels of `values` along a cell.
    private static let cell = 5
    /// Around a cell, to compare it with its surroundings.
    private static let rim = 3
    /// Brightness levels. Less is noise or compression, whatever it looks like.
    private static let leastChange = 4.0

    /// Where a place in this picture was in the one before. Pixels of `values`, from the upper left.
    typealias Way = simd_double3x3

    func change() throws -> PictureChange {
        let columns = max(1, now.width / Self.cell), rows = max(1, now.height / Self.cell)
        var best = fit(matrix_identity_double3x3, columns, rows)!
        // Something that fits as well as standing still is not worth a movement.
        for way in try ways() where isPossible(way) {
            if let other = fit(way, columns, rows), other.score < (best.way == matrix_identity_double3x3 ? 0.9 : 1) * best.score { best = other }
        }

        var change = PictureChange(columns: columns, rows: rows)
        // Grain and compression differ from film to film: what most of the picture has is the measure.
        let known = best.changes.compactMap { $0?.left }.sorted()
        guard !known.isEmpty else {
            change.isLost = true
            return change
        }
        let limit = max(Self.leastChange, 3 * known[known.count / 2])
        let isMoved = best.changes.map { ($0?.left ?? 0) > limit }
        // A cell alone is a speck.
        change.moved = isMoved.indices.filter { index in
            guard isMoved[index] else { return false }
            let (column, row) = (index % columns, index / columns)
            return (max(0, row - 1) ... min(rows - 1, row + 1)).contains { row in
                (max(0, column - 1) ... min(columns - 1, column + 1)).contains { row * columns + $0 != index && isMoved[row * columns + $0] }
            }
        }
        // Cells with something to see in them, of which most must have found their place.
        let rich = best.changes.compactMap { $0 }.filter { $0.content > Self.leastChange }
        change.isLost = 10 * rich.count > best.changes.count && 2 * rich.count { $0.left > max(Self.leastChange, 0.5 * $0.content) } > rich.count
        guard !change.isLost else {
            change.moved = []
            return change
        }
        let size = Double(now.width)
        let moves = [(0.5, 0.5), (0, 0), (1, 0), (0, 1), (1, 1)].map { x, y in
            let place = SIMD2(x * size, y * Double(now.height))
            // The other way round: the picture moves against the camera.
            return (Self.apply(best.way, place) - place) / size
        }
        change.shift = (-moves[0].x, -moves[0].y)
        change.travel = moves.reduce(0) { $0 + simd_length($1) } / Double(moves.count)
        return change
    }

    // MARK: Vision

    private func ways() throws -> [Way] {
        let handler = VNImageRequestHandler(cvPixelBuffer: before.buffer)
        let shift = VNTranslationalImageRegistrationRequest(targetedCVPixelBuffer: now.buffer)
        let plane = VNHomographicImageRegistrationRequest(targetedCVPixelBuffer: now.buffer)
        // A picture without anything in it cannot be laid over another one, and that is no error.
        try? handler.perform([shift])
        try? handler.perform([plane])
        var ways: [Way] = []
        if let found = shift.results?.first?.alignmentTransform {
            ways.append(Way(rows: [SIMD3(1, 0, found.tx), SIMD3(0, 1, found.ty), SIMD3(0, 0, 1)]))
        }
        if let found = plane.results?.first?.warpTransform {
            let columns = [found.columns.0, found.columns.1, found.columns.2].map { SIMD3<Double>(Double($0.x), Double($0.y), Double($0.z)) }
            ways.append(Way(columns))
        }
        // Vision counts the pixels of its larger picture from the lower left.
        let flip = Way(rows: [SIMD3(2, 0, 0), SIMD3(0, -2, 2 * Double(now.height)), SIMD3(0, 0, 1)])
        return ways.map { flip.inverse * $0 * flip }
    }

    private static func apply(_ way: Way, _ place: SIMD2<Double>) -> SIMD2<Double> {
        let moved = way * SIMD3(place.x, place.y, 1)
        return SIMD2(moved.x, moved.y) / moved.z
    }

    /// No corner goes further than half a picture or behind the camera, and nothing is turned inside out.
    private func isPossible(_ way: Way) -> Bool {
        let (width, height) = (Double(now.width), Double(now.height))
        let corners = [(0, 0), (width, 0), (width, height), (0, height)].map { SIMD2<Double>($0.0, $0.1) }
        guard corners.allSatisfy({ (way * SIMD3($0.x, $0.y, 1)).z > 0.2 }) else { return false }
        let moved = corners.map { Self.apply(way, $0) }
        guard zip(corners, moved).allSatisfy({ simd_length($1 - $0) < 0.6 * max(width, height) }) else { return false }
        return (0 ..< 4).allSatisfy { index in
            let (a, b, c) = (moved[index], moved[(index + 1) % 4], moved[(index + 2) % 4])
            return simd_cross(b - a, c - b).z > 0
        }
    }

    // MARK: What is left

    private struct Cell {
        /// Contrast that the other picture does not explain, in levels.
        var left: Double
        var content: Double
    }

    private struct Fit {
        var way: Way
        /// Nil where the picture before shows nothing.
        var changes: [Cell?]
        var score: Double
    }

    private func fit(_ way: Way, _ columns: Int, _ rows: Int) -> Fit? {
        var moved = [Float](repeating: .nan, count: now.values.count)
        for y in 0 ..< now.height {
            for x in 0 ..< now.width {
                let place = Self.apply(way, SIMD2(Double(x) + 0.5, Double(y) + 0.5))
                if let value = before.value(place.x - 0.5, place.y - 0.5) { moved[y * now.width + x] = value }
            }
        }
        var changes: [Cell?] = []
        for row in 0 ..< rows {
            for column in 0 ..< columns {
                let x = column * now.width / columns ..< (column + 1) * now.width / columns
                let y = row * now.height / rows ..< (row + 1) * now.height / rows
                changes.append(compare(moved, x.lowerBound - Self.rim ..< x.upperBound + Self.rim, y.lowerBound - Self.rim ..< y.upperBound + Self.rim))
            }
        }
        let known = changes.compactMap { $0 }
        guard 2 * known.count >= changes.count || way == matrix_identity_double3x3 else { return nil }
        // Something large in front of the camera must not decide, so no cell counts more than a clear change.
        let score = known.reduce(0) { $0 + min($1.left, 15) } / Double(max(1, known.count))
        return Fit(way: way, changes: changes, score: score)
    }

    /// Compares the contrast in a part of both pictures, not the brightness: light that comes and goes changes all of a
    /// small part alike. What counts is what neither picture explains of the other. Tries a pixel to each side.
    private func compare(_ moved: [Float], _ x: Range<Int>, _ y: Range<Int>) -> Cell? {
        let (x, y) = (x.clamped(to: 1 ..< now.width - 1), y.clamped(to: 1 ..< now.height - 1))
        var best: Cell?
        now.values.withUnsafeBufferPointer { now in
            moved.withUnsafeBufferPointer { moved in
                for (dx, dy) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)] {
                    var (n, a, b, aa, bb, ab) = (Float(0), Float(0), Float(0), Float(0), Float(0), Float(0))
                    for row in y {
                        let line = row * self.now.width
                        for column in x {
                            let (one, other) = (now[line + column], moved[line + dy * self.now.width + column + dx])
                            guard !other.isNaN else { continue }
                            n += 1
                            a += one
                            b += other
                            aa += one * one
                            bb += other * other
                            ab += one * other
                        }
                    }
                    guard 2 * Int(n) >= x.count * y.count else { continue }
                    let (own, others, both) = (Double(max(0, aa - a * a / n)), Double(max(0, bb - b * b / n)), Double(max(0, ab - a * b / n)))
                    let left = max(own - (others > 0 ? both * both / others : 0), others - (own > 0 ? both * both / own : 0))
                    let cell = Cell(left: (max(0, left) / Double(n)).squareRoot(), content: (max(own, others) / Double(n)).squareRoot())
                    if cell.left < best?.left ?? .infinity { best = cell }
                }
            }
        }
        return best
    }
}
