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
    func pictures(_ scenes: [Scene], repeats: [Int] = [1]) -> [SmallPicture] {
        let (width, height) = (128, 72)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
        let painter = Painter(width: width, height: height, scenes: scenes, isNumbered: false)
        return (0 ..< scenes.reduce(0) { $0 + $1.length }).flatMap { number in
            painter.draw(number, into: buffer!)
            return Array(repeating: SmallPicture(drawn: buffer!), count: repeats[number % repeats.count])
        }
    }

    func cuts(_ pictures: [SmallPicture], _ rate: FrameRate = FrameRate(25), first: Int = 0, sensitivity: Double = 1) -> [Int] {
        var search = CutSearch(first: first, rate: rate, sensitivity: sensitivity)
        pictures.forEach { search.add($0) }
        return search.result
    }

    /// One scene after the other, every one with a look of its own.
    func scenes(_ lengths: [Int], _ objects: Scene.Objects = .slow) -> [Scene] {
        lengths.enumerated().map { Scene(length: $0.element, look: $0.offset + 1, objects: objects) }
    }

    func starts(_ lengths: [Int]) -> [Int] { lengths.dropLast().reduce(into: []) { $0.append(($0.last ?? 0) + $1) } }

    @Test(arguments: rates, [Scene.Objects.none, .slow, .fast]) func hardCuts(_ rate: FrameRate, _ objects: Scene.Objects) {
        // Shots of a few frames in a row, and one frame at the beginning and at the end.
        let lengths = [1, 40, 9, 8, 7, 50, 6, 6, 30, 1]
        #expect(cuts(pictures(scenes(lengths, objects)), rate) == starts(lengths))
        #expect(cuts(pictures(scenes(lengths, objects)), rate, first: 1000) == starts(lengths).map { $0 + 1000 })
    }

    @Test func shotsOfThreeFrames() {
        let lengths = [20, 3, 3, 3, 20]
        #expect(cuts(pictures(scenes(lengths))) == starts(lengths))
    }

    @Test(arguments: 1 ..< 30) func manyLooks(_ seed: Int) {
        let scenes = (0 ..< 6).map { Scene(length: 12, look: 100 * seed + $0, objects: .slow) }
        #expect(cuts(pictures(scenes)) == [12, 24, 36, 48, 60])
    }

    @Test(arguments: rates) func whatOnlyLooksLikeACut(_ rate: FrameRate) {
        for look in 1 ... 6 {
            for disturbances in [[], [.flicker], [.noise], [.flicker, .noise]] as [Set<Scene.Disturbance>] {
                #expect(cuts(pictures([Scene(length: 60, look: look, objects: .fast, disturbances: disturbances)]), rate) == [])
            }
        }
    }

    @Test(arguments: rates) func flashes(_ rate: FrameRate) {
        for lasting in [1, 2, 3, Int(rate.framesPerSecond / 5)] {
            for disturbance in [Scene.Disturbance.flash(at: 20, lasting: lasting), .blackout(at: 20, lasting: lasting)] {
                let scenes = [Scene(length: 60, look: 1, objects: .none, disturbances: [disturbance]), Scene(length: 40, look: 2)]
                #expect(cuts(pictures(scenes), rate) == [60], "\(disturbance)")
            }
        }
    }

    /// The picture from before is back as well, but in between there was no flash.
    @Test(arguments: [FrameRate(24), FrameRate(25), FrameRate(30)]) func aShortShotIsNoFlash(_ rate: FrameRate) {
        for look in 1 ... 10 {
            let around = pictures([Scene(length: 40, look: 100 * look)])
            for length in 3 ... 6 {
                let between = pictures([Scene(length: length, look: 100 * look + length)])
                #expect(cuts(Array(around[..<20]) + between + around[20...], rate) == [20, 20 + length], "look \(look), \(length) frames")
            }
        }
    }

    /// Something passes close to the camera: half black, black, half black.
    @Test func aBlackoutThatBeginsAtTheEdge() {
        var pictures = pictures([Scene(length: 40, look: 1)])
        for number in [20, 22] { pictures[number] = pictures[number].barred(rows: 18, columns: 0, onlyFirst: true) }
        pictures[21] = pictures[21].barred(rows: 18, columns: 0)
        #expect(cuts(pictures) == [])
    }

    /// Above and below as in a film, or at the sides, and not always quite black.
    @Test(arguments: [(rows: 5, columns: 0), (rows: 8, columns: 0), (rows: 0, columns: 8), (rows: 0, columns: 18)], [UInt8(16), 34])
    func blackBars(_ bars: (rows: Int, columns: Int), _ black: UInt8) {
        for look in 1 ... 10 {
            let pictures = pictures((0 ..< 6).map { Scene(length: 12, look: 100 * look + $0) }).map { $0.barred(rows: bars.rows, columns: bars.columns, black) }
            #expect(cuts(pictures) == [12, 24, 36, 48, 60], "look \(look)")
        }
        let flash = pictures([Scene(length: 60, look: 1, objects: .none, disturbances: [.flash(at: 20, lasting: 3)])])
        #expect(cuts(flash.map { $0.barred(rows: bars.rows, columns: bars.columns, black) }) == [])
    }

    @Test(arguments: rates) func softTransitionsAreNoHardCut(_ rate: FrameRate) {
        for over in [8, 12, 25] {
            #expect(cuts(pictures([Scene(length: 40, look: 1), Scene(length: 60, look: 2, disturbances: [.dissolve(over: over)])]), rate) == [])
            #expect(cuts(pictures([Scene(length: 80, look: 3, objects: .none, disturbances: [.pan(at: 20, lasting: over)])]), rate) == [])
        }
    }

    @Test func blackAtTheEndIsNoShot() {
        let shot = Scene(length: 40, look: 1)
        let fade = Scene(length: 60, look: 2, disturbances: [.fadeOut(over: 12, black: 20)])
        #expect(cuts(pictures([shot, fade])) == [40])
        // Black at once.
        #expect(cuts(pictures([shot, Scene(length: 60, look: 2, disturbances: [.fadeOut(over: 1, black: 20)])])) == [40])
        #expect(cuts(pictures([shot, Scene(length: 41, look: 2, disturbances: [.fadeOut(over: 1, black: 1)])])) == [40])
        // A lighter black.
        #expect(cuts(pictures(scenes([40, 40])) + pictures(scenes([20])).map { $0.barred(rows: 18, columns: 0, 34) }) == [40])
        // In the middle it is one.
        #expect(cuts(pictures([Scene(length: 60, look: 2, disturbances: [.fadeOut(over: 1, black: 20)]), shot])) == [39, 60])
        // Nothing but black.
        #expect(cuts(pictures([Scene(length: 20, look: 2, disturbances: [.fadeOut(over: 1, black: 20)])])) == [])
    }

    /// 24 pictures per second in a file with more frames.
    @Test(arguments: [(FrameRate(60), [3, 2]), (FrameRate(30), [1, 1, 1, 2]), (FrameRate(120), [5])]) func repeatedPictures(_ rate: FrameRate, _ repeats: [Int]) {
        #expect(cuts(pictures([Scene(length: 60, look: 1, objects: .fast)], repeats: repeats), rate) == [])
        #expect(cuts(pictures([Scene(length: 60, look: 1, disturbances: [.pan(at: 20, lasting: 10)])], repeats: repeats), rate) == [])
        let scenes = [Scene(length: 20, look: 1, objects: .fast), Scene(length: 20, look: 2, objects: .fast)]
        let cut = (0 ..< 20).reduce(0) { $0 + repeats[$1 % repeats.count] }
        #expect(cuts(pictures(scenes, repeats: repeats), rate) == [cut])
    }

    @Test func goesOnAfterEveryFrame() throws {
        let scenes = [
            Scene(length: 20, look: 1, objects: .fast), Scene(length: 4, look: 2),
            Scene(length: 20, look: 3, disturbances: [.flash(at: 8, lasting: 3)]), Scene(length: 30, look: 4, disturbances: [.fadeOut(over: 5, black: 6)]),
        ]
        let pictures = pictures(scenes)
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

    @Test func sensitivityIsOneNumber() {
        let pictures = pictures(scenes([20, 20], .none)).map { $0.pale(0.06) }
        #expect(cuts(pictures) == [])
        #expect(cuts(pictures, sensitivity: 4) == [20])
    }

    @Test func portrait() {
        let pictures = pictures(scenes([15, 15])).map(\.turned)
        #expect(cuts(pictures) == [15])
    }
}

extension SmallPicture {
    /// Mean of the pixels in each cell, Rec.709 in video range.
    init(drawn buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let pixels = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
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
