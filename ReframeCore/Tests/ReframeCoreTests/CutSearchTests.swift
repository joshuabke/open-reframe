// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics
import CoreVideo
import Foundation
import Testing
@testable import ReframeCore

/// The search alone, on drawn pictures that were never in a file.
struct CutSearchTests {
    static let rates = [FrameRate(24000, 1001), FrameRate(25), FrameRate(30), FrameRate(60), FrameRate(120)]

    /// The scenes as small pictures. `repeats` shows every picture that often, as one number or in turn.
    func pictures(_ scenes: [Scene], repeats: [Int] = [1]) throws -> [SmallPicture] {
        let (width, height) = (128, 72)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
        let canvas = try #require(buffer), painter = Painter(width: width, height: height, scenes: scenes, isNumbered: false)
        return try (0 ..< scenes.reduce(0) { $0 + $1.length }).flatMap { number in
            try painter.draw(number, into: canvas)
            return Array(repeating: try SmallPicture(drawn: canvas), count: repeats[number % repeats.count])
        }
    }

    func cuts(_ pictures: [SmallPicture], _ rate: FrameRate = FrameRate(25), first: Int = 0, sensitivity: Double = 1) -> [Int] {
        var search = CutSearch(first: first, rate: rate, sensitivity: sensitivity)
        pictures.forEach { search.add($0) }
        return search.result
    }

    /// As a change of the frame rate with blending makes them: each one is a mixture of the two around its time.
    func converted(_ pictures: [SmallPicture], _ rates: (from: Int, to: Int)) -> [SmallPicture] {
        (0 ... (pictures.count - 1) * rates.to / rates.from).map { number in
            let (whole, rest) = (number * rates.from).quotientAndRemainder(dividingBy: rates.to)
            return rest == 0 ? pictures[whole] : pictures[whole].mixed(with: pictures[whole + 1], Double(rest) / Double(rates.to))
        }
    }

    /// One scene after the other, every one with a look of its own.
    func scenes(_ lengths: [Int], _ objects: Scene.Objects = .slow) -> [Scene] {
        lengths.enumerated().map { Scene(length: $0.element, look: $0.offset + 1, objects: objects) }
    }

    func starts(_ lengths: [Int]) -> [Int] { lengths.dropLast().reduce(into: []) { $0.append(($0.last ?? 0) + $1) } }

    @Test(arguments: rates, [Scene.Objects.none, .slow, .fast]) func hardCuts(_ rate: FrameRate, _ objects: Scene.Objects) throws {
        // Shots of a few frames in a row, and one frame at the beginning and at the end.
        let lengths = [1, 40, 9, 8, 7, 50, 6, 6, 30, 1]
        #expect(try cuts(pictures(scenes(lengths, objects)), rate) == starts(lengths))
        #expect(try cuts(pictures(scenes(lengths, objects)), rate, first: 1000) == starts(lengths).map { $0 + 1000 })
    }

    @Test func shotsOfThreeFrames() throws {
        let lengths = [20, 3, 3, 3, 20]
        #expect(try cuts(pictures(scenes(lengths))) == starts(lengths))
    }

    @Test(arguments: 1 ..< 30) func manyLooks(_ seed: Int) throws {
        let scenes = (0 ..< 6).map { Scene(length: 12, look: 100 * seed + $0, objects: .slow) }
        #expect(try cuts(pictures(scenes)) == [12, 24, 36, 48, 60])
    }

    @Test(arguments: rates) func whatOnlyLooksLikeACut(_ rate: FrameRate) throws {
        for look in 1 ... 6 {
            for disturbances in [[], [.flicker], [.noise], [.flicker, .noise]] as [Set<Scene.Disturbance>] {
                #expect(try cuts(pictures([Scene(length: 60, look: look, objects: .fast, disturbances: disturbances)]), rate) == [])
            }
        }
    }

    @Test(arguments: rates) func flashes(_ rate: FrameRate) throws {
        for lasting in [1, 2, 3, Int(rate.framesPerSecond / 5)] {
            for disturbance in [Scene.Disturbance.flash(at: 20, lasting: lasting), .blackout(at: 20, lasting: lasting)] {
                let scenes = [Scene(length: 60, look: 1, objects: .none, disturbances: [disturbance]), Scene(length: 40, look: 2)]
                #expect(try cuts(pictures(scenes), rate) == [60], "\(disturbance)")
            }
        }
    }

    /// The picture from before is back as well, but in between there was no flash.
    @Test(arguments: [FrameRate(24), FrameRate(25), FrameRate(30)]) func aShortShotIsNoFlash(_ rate: FrameRate) throws {
        for look in 1 ... 10 {
            let around = try pictures([Scene(length: 40, look: 100 * look)])
            for length in 3 ... 6 {
                let between = try pictures([Scene(length: length, look: 100 * look + length)])
                #expect(cuts(Array(around[..<20]) + between + around[20...], rate) == [20, 20 + length], "look \(look), \(length) frames")
            }
        }
    }

    /// Something passes close to the camera: half black, black, half black.
    @Test func aBlackoutThatBeginsAtTheEdge() throws {
        var pictures = try pictures([Scene(length: 40, look: 1)])
        for number in [20, 22] { pictures[number] = pictures[number].barred(rows: 18, columns: 0, onlyFirst: true) }
        pictures[21] = pictures[21].barred(rows: 18, columns: 0)
        #expect(cuts(pictures) == [])
    }

    /// Above and below as in a film, or at the sides, and not always quite black.
    @Test(arguments: [(rows: 5, columns: 0), (rows: 8, columns: 0), (rows: 0, columns: 8), (rows: 0, columns: 18)], [UInt8(16), 34])
    func blackBars(_ bars: (rows: Int, columns: Int), _ black: UInt8) throws {
        for look in 1 ... 10 {
            let pictures = try pictures((0 ..< 6).map { Scene(length: 12, look: 100 * look + $0) }).map { $0.barred(rows: bars.rows, columns: bars.columns, black) }
            #expect(cuts(pictures) == [12, 24, 36, 48, 60], "look \(look)")
        }
        let flash = try pictures([Scene(length: 60, look: 1, objects: .none, disturbances: [.flash(at: 20, lasting: 3)])])
        #expect(cuts(flash.map { $0.barred(rows: bars.rows, columns: bars.columns, black) }) == [])
    }

    @Test(arguments: rates) func softTransitionsAreNoHardCut(_ rate: FrameRate) throws {
        for over in [8, 12, 25] {
            #expect(try cuts(pictures([Scene(length: 40, look: 1), Scene(length: 60, look: 2, disturbances: [.dissolve(over: over)])]), rate) == [])
            #expect(try cuts(pictures([Scene(length: 80, look: 3, objects: .none, disturbances: [.pan(at: 20, lasting: over)])]), rate) == [])
        }
    }

    @Test func blackAtTheEndIsNoShot() throws {
        let shot = Scene(length: 40, look: 1)
        let fade = Scene(length: 60, look: 2, disturbances: [.fadeOut(over: 12, black: 20)])
        #expect(try cuts(pictures([shot, fade])) == [40])
        // Black at once.
        #expect(try cuts(pictures([shot, Scene(length: 60, look: 2, disturbances: [.fadeOut(over: 1, black: 20)])])) == [40])
        #expect(try cuts(pictures([shot, Scene(length: 41, look: 2, disturbances: [.fadeOut(over: 1, black: 1)])])) == [40])
        // A lighter black.
        #expect(try cuts(pictures(scenes([40, 40])) + pictures(scenes([20])).map { $0.barred(rows: 18, columns: 0, 34) }) == [40])
        // In the middle it is one.
        #expect(try cuts(pictures([Scene(length: 60, look: 2, disturbances: [.fadeOut(over: 1, black: 20)]), shot])) == [39, 60])
        // Nothing but black.
        #expect(try cuts(pictures([Scene(length: 20, look: 2, disturbances: [.fadeOut(over: 1, black: 20)])])) == [])
    }

    /// 24 pictures per second in a file with more frames.
    @Test(arguments: [(FrameRate(60), [3, 2]), (FrameRate(30), [1, 1, 1, 2]), (FrameRate(120), [5])]) func repeatedPictures(_ rate: FrameRate, _ repeats: [Int]) throws {
        #expect(try cuts(pictures([Scene(length: 60, look: 1, objects: .fast)], repeats: repeats), rate) == [])
        #expect(try cuts(pictures([Scene(length: 60, look: 1, disturbances: [.pan(at: 20, lasting: 10)])], repeats: repeats), rate) == [])
        let scenes = [Scene(length: 20, look: 1, objects: .fast), Scene(length: 20, look: 2, objects: .fast)]
        let cut = (0 ..< 20).reduce(0) { $0 + repeats[$1 % repeats.count] }
        #expect(try cuts(pictures(scenes, repeats: repeats), rate) == [cut])
    }

    @Test func goesOnAfterEveryFrame() throws {
        let scenes = [
            Scene(length: 20, look: 1, objects: .fast), Scene(length: 4, look: 2),
            Scene(length: 20, look: 3, disturbances: [.flash(at: 8, lasting: 3)]), Scene(length: 30, look: 4, disturbances: [.fadeOut(over: 5, black: 6)]),
        ]
        let pictures = try pictures(scenes)
        var whole = CutSearch(first: 0, rate: FrameRate(25))
        pictures.forEach { whole.add($0) }
        #expect(whole.result == [20, 24, 44])
        // Saved and read again after every single frame.
        var search = CutSearch(first: 0, rate: FrameRate(25))
        for picture in pictures {
            search.add(picture)
            search = try JSONDecoder().decode(CutSearch.self, from: JSONEncoder().encode(search))
        }
        #expect(search == whole)
    }

    /// Converted with blending: every picture is a mixture of two, and at a Cut one shows both Shots.
    @Test(arguments: [(24, 25), (25, 30), (24, 30)], [Scene.Objects.none, .slow]) func blendedToAnotherRate(_ rates: (from: Int, to: Int), _ objects: Scene.Objects) throws {
        let rate = FrameRate(Int32(rates.to))
        for look in 1 ... 4 {
            let lengths = [31, 24, 40, 37, 9, 28, 33, 12, 45, 30]
            let scenes = lengths.enumerated().map { Scene(length: $0.element, look: 100 * look + $0.offset, objects: objects) }
            let found = try cuts(converted(pictures(scenes), rates), rate)
            // Half and half may count as either.
            let halves = starts(lengths).map { Double(2 * $0 - 1) * Double(rates.to) / Double(2 * rates.from) }
            #expect(found.count == halves.count && zip(found, halves).allSatisfy { Double($0) >= $1 - 0.001 && Double($0) <= $1 + 1.001 }, "look \(look): \(found), \(halves)")
        }
        // No Cut comes of what is none in the original.
        for scene in [
            Scene(length: 80, look: 1, objects: .fast), Scene(length: 80, look: 3, objects: .none, disturbances: [.pan(at: 20, lasting: 12)]),
            Scene(length: 80, look: 2, objects: objects, disturbances: [.flash(at: 20, lasting: 2), .blackout(at: 50, lasting: 1)]),
        ] {
            #expect(try cuts(converted(pictures([scene]), rates), rate) == [], "\(scene)")
        }
    }

    /// Up to two pictures between two Shots, each of them stored as often as the file repeats its pictures.
    @Test(arguments: [(FrameRate(24000, 1001), 1), (FrameRate(25), 1), (FrameRate(30), 1), (FrameRate(50), 2), (FrameRate(120), 5)], [UInt8(16), 34, 235])
    func aGapBetweenTwoShots(_ file: (rate: FrameRate, repeats: Int), _ brightness: UInt8) throws {
        for count in 1 ... 2 {
            for look in 1 ... 2 {
                let shots = try [20, 24].enumerated().map { try pictures([Scene(length: $0.element, look: 100 * look + $0.offset)], repeats: [file.repeats]) }
                let gap = Array(repeating: SmallPicture(even: brightness), count: count * file.repeats)
                #expect(cuts(shots[0] + gap + shots[1], file.rate) == [(20 + count) * file.repeats], "look \(look), \(count)")
                let barred = (shots[0] + gap + shots[1]).map { $0.barred(rows: 0, columns: 21) }
                #expect(cuts(barred, file.rate) == [(20 + count) * file.repeats], "look \(look), \(count), with bars")
            }
        }
    }

    /// The dark or white pictures after a Cut are no gap but the new Shot itself, in which something small happens soon.
    @Test(arguments: [FrameRate(24), FrameRate(25), FrameRate(30)], [1, 2, 4]) func aShotThatBeginsDarkOrWhite(_ rate: FrameRate, _ after: Int) throws {
        for look in 1 ... 6 {
            let before = try pictures([Scene(length: 40, look: 100 * look)])
            let dark = try pictures([Scene(length: 30, look: 100 * look + 1)]).map { $0.dark(0.1) }
            // A small lamp goes on.
            let lamp = dark.enumerated().map { $0.offset < after ? $0.element : $0.element.filled(rows: 8 ..< 12, columns: 40 ..< 46, 200) }
            #expect(cuts(before + lamp, rate) == [40], "look \(look), lamp")
            // A white studio, a little less white as somebody gets up in front of it.
            let studio = (0 ..< 30).map { SmallPicture(even: 225).filled(rows: ($0 < after ? 27 : 26) ..< 36, columns: 10 ..< 60, 70) }
            #expect(cuts(before + studio, rate) == [40], "look \(look), studio")
        }
    }

    @Test(arguments: [FrameRate(24), FrameRate(25), FrameRate(30)]) func aShortDissolveIsNoHardCut(_ rate: FrameRate) throws {
        for look in 1 ... 4 {
            for over in 2 ... 4 {
                let scenes = [Scene(length: 40, look: 100 * look), Scene(length: 40, look: 100 * look + 1, disturbances: [.dissolve(over: over)])]
                #expect(try cuts(pictures(scenes), rate) == [], "look \(look) over \(over)")
            }
        }
    }

    /// A mixture on the way into black that lasts to the end belongs to the Shot before it, as the black does.
    @Test func blendedIntoBlackAtTheEnd() throws {
        let black = Array(repeating: SmallPicture(even: 16), count: 20)
        let shots = try pictures(scenes([30, 30]))
        for share in [0.3, 0.7] {
            #expect(cuts(shots + [shots[59].mixed(with: black[0], share)] + black) == [30])
        }
    }

    /// A portrait video in a wide file, and a dark one at that.
    @Test(arguments: [18, 21], [1, 0.25]) func aNarrowPictureBetweenBars(_ columns: Int, _ light: Double) throws {
        for look in 1 ... 4 {
            let wide = try pictures((0 ..< 6).map { Scene(length: 30, look: 100 * look + $0) }).map { $0.dark(light) }
            let narrow = wide.map { $0.barred(rows: 0, columns: columns) }
            #expect(cuts(narrow) == cuts(narrow.map { $0.stretched(columns: columns) }), "look \(look)")
            // Bars that come and go.
            let both = Array(wide[..<60]) + narrow[60 ..< 150] + wide[150...]
            #expect(cuts(both) == cuts(wide), "look \(look), only for a while")
        }
    }

    /// Black on all sides, but no bars: only what moves in the middle is lit. The same numbers as for any other picture.
    @Test func aDarkStageHasNoBars() throws {
        for look in 1 ... 3 {
            let stage = try pictures([Scene(length: 20, look: look, objects: .fast)]).map { $0.barred(rows: 10, columns: 20) }
            for picture in stage { #expect(picture.share(without: picture.bars) == 1) }
        }
        let text = try pictures(scenes([40, 40])).map { $0.dark(0.5).barred(rows: 14, columns: 18, 16) }
        #expect(text.allSatisfy { $0.share(without: $0.bars) == 1 })
        // One side only, or not of one black.
        let lit = try pictures([Scene(length: 1, look: 1)])[0]
        #expect(lit.share(without: lit.barred(rows: 0, columns: 18, onlyFirst: true).bars) == 1)
        let uneven = lit.barred(rows: 0, columns: 18, 34).mixed(with: lit, 0.1)
        #expect(uneven.share(without: uneven.bars) == 1)
        // Dark at both sides, but not equally far.
        #expect(lit.share(without: lit.barred(rows: 0, columns: 14).barred(rows: 0, columns: 18, onlyFirst: true).bars) == 1)
        #expect(lit.barred(rows: 0, columns: 16).bars == .init(top: 0, bottom: 0, left: 16, right: 16))
    }

    @Test func sensitivityIsOneNumber() throws {
        let pictures = try pictures(scenes([20, 20], .none)).map { $0.pale(0.06) }
        #expect(cuts(pictures) == [])
        #expect(cuts(pictures, sensitivity: 4) == [20])
    }

    @Test func portrait() throws {
        let pictures = try pictures(scenes([15, 15])).map(\.turned)
        #expect(cuts(pictures) == [15])
    }
}

extension SmallPicture {
    /// Mean of the pixels in each cell, Rec.709 in video range.
    init(drawn buffer: CVPixelBuffer) throws {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let pixels = try #require(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let (stride, across, down) = (CVPixelBufferGetBytesPerRow(buffer), CVPixelBufferGetWidth(buffer) / Self.long, CVPixelBufferGetHeight(buffer) / Self.short)
        var (brightness, color) = ([UInt8](), [UInt8]())
        for cell in 0 ..< Self.long * Self.short {
            var sum = SIMD3<Double>.zero
            for y in 0 ..< down {
                var pixel = pixels + (cell / Self.long * down + y) * stride + cell % Self.long * across * 4
                for _ in 0 ..< across {
                    sum += SIMD3(Double(pixel[2]), Double(pixel[1]), Double(pixel[0]))
                    pixel += 4
                }
            }
            sum /= Double(across * down) * 255
            let luma = 0.2126 * sum.x + 0.7152 * sum.y + 0.0722 * sum.z
            brightness.append(UInt8((16 + 219 * luma).rounded()))
            color.append(UInt8((128 + 224 * (sum.z - luma) / 1.8556).rounded()))
            color.append(UInt8((128 + 224 * (sum.x - luma) / 1.5748).rounded()))
        }
        self.init(width: Self.long, height: Self.short, brightness: brightness, color: color)
    }

    /// Every cell the same grey.
    init(even brightness: UInt8) {
        let cells = Self.long * Self.short
        self.init(width: Self.long, height: Self.short, brightness: Array(repeating: brightness, count: cells), color: Array(repeating: 128, count: 2 * cells))
    }

    /// The same picture with one part in an even grey.
    func filled(rows: Range<Int>, columns: Range<Int>, _ level: UInt8) -> SmallPicture {
        var brightness = brightness
        for row in rows { for column in columns { brightness[row * width + column] = level } }
        return SmallPicture(width: width, height: height, brightness: brightness, color: color)
    }

    /// This share of the other picture, the rest of this one.
    func mixed(with other: SmallPicture, _ share: Double) -> SmallPicture {
        let mix = { (a: [UInt8], b: [UInt8]) in zip(a, b).map { UInt8((Double($0) * (1 - share) + Double($1) * share).rounded()) } }
        return SmallPicture(width: width, height: height, brightness: mix(brightness, other.brightness), color: mix(color, other.color))
    }

    /// The same picture with this share of its light.
    func dark(_ share: Double) -> SmallPicture {
        let less = { (cells: [UInt8], none: Double) in cells.map { UInt8((none + (Double($0) - none) * share).rounded()) } }
        return SmallPicture(width: width, height: height, brightness: less(brightness, 16), color: less(color, 128))
    }

    /// Only what lies between two bars, over the whole width.
    func stretched(columns: Int) -> SmallPicture {
        let cells = (0 ..< width * height).map { $0 / width * width + columns + 1 + $0 % width * (width - 2 * columns - 2) / width }
        return SmallPicture(width: width, height: height, brightness: cells.map { brightness[$0] }, color: cells.flatMap { [color[2 * $0], color[2 * $0 + 1]] })
    }

    /// The same picture with this share of its contrast.
    func pale(_ share: Double) -> SmallPicture {
        let less = { (cells: [UInt8]) in cells.map { UInt8((128 + (Double($0) - 128) * share).rounded()) } }
        return SmallPicture(width: width, height: height, brightness: less(brightness), color: less(color))
    }

    /// The same picture with black bars of so many cells. The next cell is half covered.
    func barred(rows: Int, columns: Int, _ black: UInt8 = 16, onlyFirst: Bool = false) -> SmallPicture {
        // Twice the covered part of a cell in one direction.
        let covered = { (place: Int, bar: Int, all: Int) in
            let place = onlyFirst ? place : min(place, all - 1 - place)
            return bar == 0 || place > bar ? 0 : place == bar ? 1 : 2
        }
        var (brightness, color) = (brightness, color)
        for cell in brightness.indices {
            switch max(covered(cell / width, rows, height), covered(cell % width, columns, width)) {
            case 1: brightness[cell] = brightness[cell] / 2 + black / 2
            case 2: (brightness[cell], color[2 * cell], color[2 * cell + 1]) = (black, 128, 128)
            default: break
            }
        }
        return SmallPicture(width: width, height: height, brightness: brightness, color: color)
    }

    /// Rows become columns.
    var turned: SmallPicture {
        let cells = (0 ..< width).flatMap { x in (0 ..< height).map { y in y * width + x } }
        return SmallPicture(width: height, height: width, brightness: cells.map { brightness[$0] }, color: cells.flatMap { [color[2 * $0], color[2 * $0 + 1]] })
    }
}
