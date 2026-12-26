// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Accelerate
import CoreVideo

/// A picture so small that only what matters for a Cut is left: 64 by 36 cells of brightness and colour.
struct SmallPicture: Equatable, Sendable {
    static let (long, short) = (64, 36)

    let width: Int
    let height: Int
    let brightness: [UInt8]
    /// Cb and Cr, alternating.
    let color: [UInt8]

    init(width: Int, height: Int, brightness: [UInt8], color: [UInt8]) {
        precondition(brightness.count == width * height && color.count == 2 * width * height)
        (self.width, self.height, self.brightness, self.color) = (width, height, brightness, color)
    }

    /// - Parameter buffer: a picture of the Proxy, 8 bit in two planes, video range.
    init(_ buffer: CVPixelBuffer) throws {
        precondition(CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        let isUpright = CVPixelBufferGetWidth(buffer) < CVPixelBufferGetHeight(buffer)
        let (width, height) = isUpright ? (Self.short, Self.long) : (Self.long, Self.short)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let shrink = { (plane: Int, channels: Int, scale: (UnsafePointer<vImage_Buffer>, UnsafePointer<vImage_Buffer>, UnsafeMutableRawPointer?, vImage_Flags) -> vImage_Error) in
            var source = vImage_Buffer(
                data: CVPixelBufferGetBaseAddressOfPlane(buffer, plane), height: vImagePixelCount(CVPixelBufferGetHeightOfPlane(buffer, plane)),
                width: vImagePixelCount(CVPixelBufferGetWidthOfPlane(buffer, plane)), rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            )
            var error = vImage_Error(kvImageNoError)
            let cells = [UInt8](unsafeUninitializedCapacity: width * height * channels) { cells, count in
                var target = vImage_Buffer(data: cells.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * channels)
                error = scale(&source, &target, nil, vImage_Flags(kvImageDoNotTile))
                count = width * height * channels
            }
            guard error == kvImageNoError else { throw CocoaError(.featureUnsupported) }
            return cells
        }
        self.init(width: width, height: height, brightness: try shrink(0, 1, vImageScale_Planar8), color: try shrink(1, 2, vImageScale_CbCr8))
    }

    /// Mean change of a cell, colour counted half: 0 for the same picture, about 50 for a usual Cut.
    func change(from other: SmallPicture) -> Double {
        let difference = { (a: [UInt8], b: [UInt8]) in zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) } }
        return (Double(difference(brightness, other.brightness)) + Double(difference(color, other.color)) / 2) / Double(brightness.count)
    }

    /// Video black is 16, but films have a lighter one, and grain and the last trace of a fade are let through. Writing is
    /// not.
    private static let black: UInt8 = 40
    var isBlack: Bool { brightness.allSatisfy { $0 <= Self.black } }

    /// Nothing but white, apart from black bars and what is left of an edge.
    var isWhite: Bool {
        let (rows, columns) = area(with: self)
        let white = rows.reduce(0) { sum, row in sum + columns.count { brightness[row * width + $0] >= 200 } }
        return 5 * white >= 4 * rows.count * columns.count
    }

    /// Rows and columns at each side that are bars.
    struct Bars: Codable, Equatable, Sendable {
        /// As good as endless.
        static let all = Bars(top: .max, bottom: .max, left: .max, right: .max)

        var top: Int
        var bottom: Int
        var left: Int
        var right: Int

        func common(with other: Bars) -> Bars {
            Bars(top: min(top, other.top), bottom: min(bottom, other.bottom), left: min(left, other.left), right: min(right, other.right))
        }
    }

    /// Bars are of one even black.
    var bars: Bars {
        let level = Int(brightness[0])
        let isBar = { (cell: Int) in brightness[cell] <= Self.black && abs(Int(brightness[cell]) - level) <= 3 }
        let isRow = { (row: Int) in (0 ..< width).allSatisfy { isBar(row * width + $0) } }
        let isColumn = { (column: Int) in (0 ..< height).allSatisfy { isBar($0 * width + column) } }
        let (rows, columns) = (0 ..< height / 2, 0 ..< width / 2)
        return Bars(
            top: rows.prefix(while: isRow).count, bottom: rows.prefix { isRow(height - 1 - $0) }.count,
            left: columns.prefix(while: isColumn).count, right: columns.prefix { isColumn(width - 1 - $0) }.count
        )
    }

    /// How much of the picture lies between the bars. They are equally wide on both sides, but for a rounded cell: a stage
    /// that is dark at its sides seldom is. Black at all four sides is no bar either but something small on black, such as
    /// writing, and so is a very narrow picture.
    func share(without bars: Bars) -> Double {
        guard abs(bars.top - bars.bottom) <= 1, abs(bars.left - bars.right) <= 1 else { return 1 }
        let (rows, columns) = (min(bars.top, bars.bottom), min(bars.left, bars.right))
        guard (rows > 0) != (columns > 0) else { return 1 }
        let share = max(0, 1 - 2 * Double(rows) / Double(height)) * max(0, 1 - 2 * Double(columns) / Double(width))
        return share >= 0.2 ? share : 1
    }

    /// Almost white: a quarter of the picture is as bright as it gets, and next to nothing is darker than in the other.
    func isWashedOut(from other: SmallPicture) -> Bool {
        let (rows, columns) = area(with: other)
        var (white, darker) = (0, 0)
        for row in rows {
            for cell in row * width + columns.lowerBound ..< row * width + columns.upperBound {
                if brightness[cell] >= 200 { white += 1 } else if Int(brightness[cell]) < Int(other.brightness[cell]) - 10 { darker += 1 }
            }
        }
        let cells = rows.count * columns.count
        return 4 * white >= cells && 10 * darker <= cells
    }

    /// The cells without the black bars that both pictures have. All of them if only a small part would be left: that is
    /// writing on black, not a picture with bars.
    func area(with other: SmallPicture) -> (rows: Range<Int>, columns: Range<Int>) {
        let isDark = zip(brightness, other.brightness).map { max($0, $1) <= Self.black }
        let (rows, columns) = (0 ..< height, 0 ..< width)
        let isUsedRow = { (row: Int) in !columns.allSatisfy { isDark[row * width + $0] } }
        let isUsedColumn = { (column: Int) in !rows.allSatisfy { isDark[$0 * width + column] } }
        guard let top = rows.first(where: isUsedRow), let bottom = rows.last(where: isUsedRow),
              let left = columns.first(where: isUsedColumn), let right = columns.last(where: isUsedColumn),
              5 * (bottom - top + 1) >= height, 5 * (right - left + 1) >= width else { return (rows, columns) }
        return (top ..< bottom + 1, left ..< right + 1)
    }

    /// How much of the edges of two pictures lies in the same place, 1 for all of it and 0 for none. Neither light nor
    /// a movement of a few cells changes it much, a Cut always does.
    func likeness(to other: SmallPicture) -> Double {
        // The edges of black bars lie in the same place in every Shot.
        let area = area(with: other)
        let (a, b) = (edges(in: area), other.edges(in: area))
        let reach = width > height ? (x: 4, y: 2) : (x: 2, y: 4)
        var best = -1.0
        for dy in -reach.y ... reach.y {
            for dx in -reach.x ... reach.x {
                let columns = vDSP_Length(width - abs(dx))
                var (both, own, others) = (0.0, 0.0, 0.0)
                for (a, b) in [(a.across, b.across), (a.down, b.down)] {
                    a.withUnsafeBufferPointer { a in
                        b.withUnsafeBufferPointer { b in
                            var sum: Float = 0
                            for row in max(0, dy) ..< height + min(0, dy) {
                                let a = a.baseAddress! + row * width + max(0, dx), b = b.baseAddress! + (row - dy) * width + max(0, -dx)
                                vDSP_dotpr(a, 1, b, 1, &sum, columns)
                                both += Double(sum)
                                vDSP_svesq(a, 1, &sum, columns)
                                own += Double(sum)
                                vDSP_svesq(b, 1, &sum, columns)
                                others += Double(sum)
                            }
                        }
                    }
                }
                best = max(best, both / ((own * others).squareRoot() + 1))
            }
        }
        return best
    }

    /// Difference in brightness between the two neighbours of each cell. The rim stays 0, and where the area ends inside
    /// the picture two cells more: the first may be half a bar, and the second has it as its neighbour.
    private func edges(in area: (rows: Range<Int>, columns: Range<Int>)) -> (across: [Float], down: [Float]) {
        let inner = { (used: Range<Int>, all: Int) in (used.lowerBound == 0 ? 0 : used.lowerBound + 2) ..< (used.upperBound == all ? all : used.upperBound - 2) }
        let (rows, columns) = (inner(area.rows, height), inner(area.columns, width))
        let values = vDSP.integerToFloatingPoint(brightness, floatingPointType: Float.self)
        var (across, down) = ([Float](repeating: 0, count: values.count), [Float](repeating: 0, count: values.count))
        values.withUnsafeBufferPointer { values in
            let between = columns.clamped(to: 1 ..< width - 1)
            for row in rows {
                let start = row * width
                let cell = values.baseAddress! + start
                across.withUnsafeMutableBufferPointer {
                    vDSP_vsub(cell + between.lowerBound - 1, 1, cell + between.lowerBound + 1, 1, $0.baseAddress! + start + between.lowerBound, 1, vDSP_Length(between.count))
                }
                guard row > 0, row < height - 1 else { continue }
                down.withUnsafeMutableBufferPointer {
                    vDSP_vsub(cell + columns.lowerBound - width, 1, cell + columns.lowerBound + width, 1, $0.baseAddress! + start + columns.lowerBound, 1, vDSP_Length(columns.count))
                }
            }
        }
        return (across, down)
    }
}

/// Saved as data, which takes a third of the space of a list of numbers.
extension SmallPicture: Codable {
    private enum Key: CodingKey { case width, height, brightness, color }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        let (width, height) = (try container.decode(Int.self, forKey: .width), try container.decode(Int.self, forKey: .height))
        let brightness = [UInt8](try container.decode(Data.self, forKey: .brightness)), color = [UInt8](try container.decode(Data.self, forKey: .color))
        guard [width, height].sorted() == [Self.short, Self.long], brightness.count == width * height, color.count == 2 * brightness.count else {
            throw DecodingError.dataCorruptedError(forKey: .brightness, in: container, debugDescription: "not a small picture")
        }
        self.init(width: width, height: height, brightness: brightness, color: color)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(width, forKey: .width)
        try container.encode(height, forKey: .height)
        try container.encode(Data(brightness), forKey: .brightness)
        try container.encode(Data(color), forKey: .color)
    }
}
