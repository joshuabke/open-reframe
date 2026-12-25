// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Foundation
import Synchronization
import Testing
@testable import ReframeCore

private let still = Framing(path: CropPath(still: KeyCrop(cx: 0.5, cy: 0.5, s: 1)))

/// One after the other: the encoder of a Mac takes only so many videos at once.
@Suite(.serialized, .timeLimit(.minutes(5)), .needs(.h264), .needs(.metal)) struct ExportTests {
    /// Pictures that come unevenly, 600 ticks a second.
    private static func uneven(_ count: Int) -> TestVideo {
        var ticks: [Int64] = [0]
        for number in 0 ..< count { ticks.append(ticks.last! + [20, 21, 25, 13, 19, 48, 5][number * number % 7]) }
        return TestVideo(timescale: 600, ticks: ticks)
    }

    // MARK: Frames

    /// Three fields side by side, dark, grey and light, each with the number of the picture. The Crop of a Shot shows one
    /// of them, so a frame of the film says which picture it is and whose Crop it has.
    private func paintFields(_ number: Int, _ picture: CVPixelBuffer) {
        picture.paint(0) { x, y in
            let (field, column, row) = (x / 160, Double(x % 160) / 160, Double(y) / 180)
            guard row >= 1 - NumberStrip.height else { return ([40, 120, 200][field], 0) }
            let isUpper = row < 1 - NumberStrip.height / 2
            return ((number >> Int(column * Double(NumberStrip.bits)) & 1 == 1) == isUpper ? 235 : 16, 0)
        }
        picture.paint(1) { _, _ in (128, 128) }
    }

    @Test(arguments: [
        TestVideo.constant((24000, 1001), timescale: 24000, count: 75), .constant((60000, 1001), timescale: 90000, count: 75),
        .constant((30000, 1001), timescale: 600, count: 75), uneven(75),
    ]) func theCropChangesOnTheFirstFrameOfAShot(_ video: TestVideo) async throws {
        try await withTemporaryFolder { folder in
            let (original, film) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
            try await TestFilm(width: 480, height: 180, video: video).write(to: original, paint: paintFields)
            let source = try await Source(url: original)
            let length = source.timeline.length
            // Very short Shots too. The first frames are not in the Range.
            var (shots, fields, start) = ([Export.Shot](), [Int](), 3)
            for (index, count) in [7, 1, 12, 2, 1, 20, length].enumerated() where start < length {
                let field = [0, 2, 1, 0, 1, 2, 0][index], end = min(start + count, length)
                shots.append(.init(frames: start ..< end, framing: Framing(path: CropPath(still: KeyCrop(cx: (Double(field) + 0.5) / 3, cy: 0.5, s: 1)))))
                fields += Array(repeating: field, count: end - start)
                start = end
            }
            let export = try Export(source, shots: shots, targetRatio: 160.0 / 180, size: .maximum)
            #expect((export.width, export.height, export.codec) == (160, 180, .h264))
            let seen = Mutex(0)
            let result = try await export.run(to: film) { done in seen.withLock { $0 += 1; #expect($0 == done) } }
            #expect(result == .init(frames: length - 3, sound: .none))

            let made = try await Source(url: film)
            #expect(made.timeline.rate == source.timeline.rate && made.timeline.isConstant && made.timeline.zero == .zero)
            #expect(made.timeline.length == length - 3)
            let expected = video.expected(source.timeline.rate, length: length)
            var numbers: [Int?] = [], places: [Int] = []
            for try await frame in made.frames() {
                numbers.append(NumberStrip.read(frame.pixelBuffer))
                places.append(Int((frame.pixelBuffer.values(0)[80, 60] - 40) / 80 + 0.5))
            }
            #expect(numbers == Array(expected[3...]))
            #expect(places == fields)
        }
    }

    /// Through both encoders: a soft spot under a still Crop and under a slow Movement, in 10 bit. One pixel of the Source
    /// is six of the film. What is left comes from the encoders, the drawing is measured in PictureDrawingTests.
    @Test(.needs(.hevc10)) func theFilmDoesNotJitter() async throws {
        try await withTemporaryFolder { folder in
            let (original, film) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
            var recipe = TestFilm(video: .constant((25, 1), timescale: 600, count: 100))
            (recipe.width, recipe.height, recipe.pixelFormat) = (640, 360, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
            try await recipe.write(to: original) { _, picture in
                picture.paint(0) { x, y in (200 + 600 * exp(-(pow(Double(x) - 320, 2) + pow(Double(y) - 180, 2)) / (2 * 14 * 14)), 0) }
                picture.paint(1) { _, _ in (512, 512) }
            }
            let source = try await Source(url: original)
            let path = CropPath(start: KeyCrop(cx: 0.47, cy: 0.5, s: 0.9), end: KeyCrop(cx: 0.53, cy: 0.5, s: 0.9))
            let export = try Export(source, shots: [.init(frames: 0 ..< 40, framing: Framing(path: CropPath(still: path.start))), .init(frames: 40 ..< 100, framing: Framing(path: path))], targetRatio: 9.0 / 16, codec: .hevc)
            _ = try await export.run(to: film)
            var places: [Double] = []
            for try await frame in try await Source(url: film).frames() { places.append(4 * frame.pixelBuffer.values(0, every: 4).spot(on: 200, noise: 8).x + 0.5) }
            let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: Double(export.width) / Double(export.height), rate: FrameRate(25))
            let errors = places.enumerated().map { frame, place in
                let crop = frame < 40 ? formula.crop(CropPath(still: path.start), zoom: 1, at: frame, of: 40) : formula.crop(path, zoom: 1, at: frame - 40, of: 60)
                return place - (320.5 / 640 - crop.cx + crop.w / 2) / crop.w * Double(export.width)
            }
            let rest = errors[..<40].max()! - errors[..<40].min()!, moving = errors[40...].map(abs).max()!
            print("in the film: still Shot moves by \(rest) px, Movement off by \(moving) px at most")
            #expect(rest < 0.4 && moving < 0.4)
        }
    }

    // MARK: Values and tags

    private static let wide = ColorTags(primaries: AVVideoColorPrimaries_P3_D65, transfer: AVVideoTransferFunction_ITU_R_709_2, matrix: AVVideoYCbCrMatrix_ITU_R_709_2)
    private static let old = ColorTags(primaries: AVVideoColorPrimaries_SMPTE_C, transfer: AVVideoTransferFunction_ITU_R_709_2, matrix: AVVideoYCbCrMatrix_ITU_R_601_4)
    private static let log = ColorTags(primaries: AVVideoColorPrimaries_ITU_R_2020, transfer: nil, matrix: AVVideoYCbCrMatrix_ITU_R_2020)

    @Test(.needs(.hevc10), arguments: [
        (kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, ColorTags.rec709, Export.Codec.h264),
        (kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, .rec709, .h264),
        (kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, .rec709, .hevc),
        (kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, old, .h264),
        (kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, ColorTags(), .h264),
        (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, wide, .hevc),
        (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, log, .hevc),
        (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, log, .h264),
        (kCVPixelFormatType_420YpCbCr10BiPlanarFullRange, PictureDrawingTests.hlg, .hevc),
        (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, PictureDrawingTests.pq, .hevc),
    ]) func valuesAndTagsStay(_ format: OSType, _ tags: ColorTags, _ codec: Export.Codec) async throws {
        try await withTemporaryFolder { folder in
            let (original, film) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
            let plane = try #require(PlaneFormat(format)), levels = plane.levels(of: 0)
            // 16 greys from black to white.
            try await TestFilm(pixelFormat: format, tags: tags, video: .constant((25, 1), timescale: 600, count: 10)).write(to: original) { _, picture in
                picture.paint(0) { x, _ in (levels.zero + levels.span * Double(x / 20) / 15, 0) }
                picture.paint(1) { _, _ in (plane.levels(of: 1).zero, plane.levels(of: 1).zero) }
            }
            let source = try await Source(url: original)
            print("asked for \(tags), stored \(source.facts.colorTags), full range \(source.facts.isFullRange), colour at \(source.facts.chromaLocation ?? "-")")
            #expect(source.facts.colorTags == tags && source.facts.isFullRange == plane.isFullRange)
            _ = try await Export(source, shots: [.init(frames: 0 ..< 10, framing: still)], targetRatio: 16.0 / 9, size: .maximum, codec: codec).run(to: film)

            let made = try await Source(url: film)
            print("in the film \(made.facts.colorTags), full range \(made.facts.isFullRange), colour at \(made.facts.chromaLocation ?? "-")")
            #expect(made.facts.colorTags == tags && made.facts.isFullRange == plane.isFullRange)
            #expect((made.facts.width, made.facts.height, made.facts.bitDepth, made.facts.chroma) == (320, 180, codec == .h264 ? 8 : 10, .half))
            #expect(made.facts.codec == (codec == .h264 ? "avc1" : "hvc1"))
            let new = try #require(PlaneFormat(made.facts.pixelFormat)).levels(of: 0)
            for try await frame in made.frames(5 ..< 6) {
                let values = frame.pixelBuffer.values(0)
                for grey in 0 ..< 16 {
                    let found = values[grey * 20 + 10, 90], expected = new.zero + new.span * Double(grey) / 15
                    #expect(abs(found - expected) <= (codec == .h264 ? 1.5 : 2.5), "grey \(grey): \(found), not \(expected)")
                }
            }
        }
    }

    /// The decoder is asked for planes of 4:2:2, and 10 bit stay 10 bit.
    @Test(.needs(.hevc10), .needs(.prores422)) func proRes() async throws {
        try await withTemporaryFolder { folder in
            let (original, film) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
            var recipe = TestFilm(video: .constant((25, 1), timescale: 600, count: 5))
            (recipe.pixelFormat, recipe.codec, recipe.tags) = (kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange, .proRes422HQ, Self.log)
            // Steps of three codes, which 8 bit could not hold.
            try await recipe.write(to: original) { _, picture in
                picture.paint(0) { x, _ in (400 + 3 * Double(x / 20), 0) }
                picture.paint(1) { _, _ in (500, 530) }
            }
            let source = try await Source(url: original)
            #expect((source.facts.codec, source.facts.bitDepth, source.facts.chroma) == ("apch", 10, .wide))
            _ = try await Export(source, shots: [.init(frames: 0 ..< 5, framing: still)], targetRatio: 16.0 / 9, size: .maximum, codec: .hevc).run(to: film)
            let made = try await Source(url: film)
            #expect(made.facts.colorTags == source.facts.colorTags && made.facts.bitDepth == 10)
            for try await frame in made.frames(2 ..< 3) {
                let values = frame.pixelBuffer.values(0), found = (0 ..< 16).map { values[$0 * 20 + 10, 90] }
                print("ProRes: \(found)")
                #expect(found.enumerated().allSatisfy { abs($0.element - 400 - 3 * Double($0.offset)) <= 1.5 })
                #expect(abs(frame.pixelBuffer.values(1)[80, 45] - 500) <= 1.5 && abs(frame.pixelBuffer.values(2)[80, 45] - 530) <= 1.5)
            }
        }
    }

    /// Fields of a known light in HDR: skin, red, green, blue, grey and white on paper. In H.264 they are Rec.709 and look
    /// the same, not paler. In HEVC every value stays. The app says before the export which of the two it will be.
    @Test(.needs(.hevc10), arguments: [PictureDrawingTests.hlg, PictureDrawingTests.pq], [Export.Codec.h264, .hevc])
    func hdr(_ tags: ColorTags, _ codec: Export.Codec) async throws {
        let light = [[80.0, 40, 30], [90, 12, 10], [15, 80, 15], [10, 14, 85], [50, 50, 50], [203, 203, 203]]
        let stored = light.map { PictureDrawingTests.codes(PictureDrawingTests.wide($0), isPQ: tags.isPQ) }
        try await withTemporaryFolder { folder in
            let (original, film) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
            let recipe = TestFilm(width: 384, height: 216, pixelFormat: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, tags: tags, video: .constant((25, 1), timescale: 600, count: 5))
            try await recipe.write(to: original) { _, picture in
                picture.paint(0) { x, _ in (stored[x / 64].0, 0) }
                picture.paint(1) { x, _ in (stored[x / 32].1, stored[x / 32].2) }
            }
            let source = try await Source(url: original)
            #expect(source.facts.isHDR && source.facts.staysHDR(in: codec) == (codec == .hevc))
            _ = try await Export(source, shots: [.init(frames: 0 ..< 5, framing: still)], targetRatio: 16.0 / 9, size: .maximum, codec: codec).run(to: film)

            let made = try await Source(url: film)
            print("\(tags.transfer ?? "-") as \(codec): \(made.facts.codec), \(made.facts.bitDepth) bit, \(made.facts.colorTags)")
            #expect(made.facts.isHDR == source.facts.staysHDR(in: codec))
            #expect(made.facts.colorTags == (codec == .hevc ? tags : .rec709))
            #expect((made.facts.codec, made.facts.bitDepth, made.facts.isFullRange) == (codec == .hevc ? ("hvc1", 10, false) : ("avc1", 8, false)))
            for try await frame in made.frames(2 ..< 3) {
                let planes = (0 ..< 3).map { frame.pixelBuffer.values($0) }
                for (field, light) in light.enumerated() {
                    let found = [planes[0][field * 64 + 32, 108], planes[1][field * 32 + 16, 54], planes[2][field * 32 + 16, 54]]
                    // What is brighter than half of white on paper is bent, see `bothKindsOfHDRLookTheSame`.
                    let isWhite = light[0] == 203
                    let expected = codec == .hevc ? [stored[field].0, stored[field].1, stored[field].2] : isWhite ? [211, 128, 128] : PictureDrawingTests.rec709Codes(light)
                    print("\(light): \(found), expected \(expected)")
                    #expect(zip(found, expected).allSatisfy { abs($0 - $1) <= (codec == .hevc ? 4 : 2.5) }, "\(light): \(found), not \(expected)")
                }
            }
        }
    }

    /// The place of the colour samples comes from the file. Compared with what the decoder hands out, because encoders
    /// move the colour of so small a spot a little.
    @Test(.needs(.hevc10), arguments: ["Left", "TopLeft"]) func placeOfTheColour(_ location: String) async throws {
        try await withTemporaryFolder { folder in
            let original = folder.appendingPathComponent("original.mov")
            var recipe = TestFilm(video: .constant((25, 1), timescale: 600, count: 3))
            (recipe.pixelFormat, recipe.chromaLocation) = (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, location)
            try await recipe.write(to: original) { _, picture in
                picture.paint(0) { _, _ in (200, 0) }
                picture.paint(1) { x, y in
                    let value = 300 * exp(-(pow(Double(x) - 80, 2) + pow(Double(y) - 45, 2)) / (2 * 5 * 5))
                    return (512 + value, 512 - value)
                }
            }
            let source = try await Source(url: original)
            #expect(source.facts.chromaLocation == location)
            let drawing = try PictureDrawing(source.facts, to: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
            let result = makePicture(960, 540, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
            for try await frame in source.frames(1 ..< 2) {
                try drawing.draw(frame.pixelBuffer, everything, into: result)
                let stored = frame.pixelBuffer.values(1).spot(on: 512, noise: 4), drawn = result.values(1).spot(on: 512, noise: 4)
                // Three times as large, and in the film the colour lies at the left.
                let expected = (x: 3 * (2 * stored.x + 0.5), y: 3 * (2 * stored.y + (location == "Left" ? 1 : 0.5)))
                #expect(abs(2 * drawn.x + 0.5 - expected.x) < 0.3 && abs(2 * drawn.y + 1 - expected.y) < 0.3, "\(drawn), not \(expected)")
            }
        }
    }

    /// The film stands upright, the way the system itself shows the original.
    @Test(arguments: [0, 90, 180, 270], [false, true]) func turnedLikeInThePlayer(_ rotation: Int, _ isMirrored: Bool) async throws {
        try await withTemporaryFolder { folder in
            let (original, film) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
            var recipe = TestFilm(video: .constant((25, 1), timescale: 600, count: 3))
            recipe.transform = CGAffineTransform(scaleX: isMirrored ? -1 : 1, y: 1).concatenating(CGAffineTransform(rotationAngle: CGFloat(rotation) * .pi / 180))
            // Light in the upper left corner, grey in the upper right one.
            try await recipe.write(to: original) { _, picture in
                picture.paint(0) { x, y in (y > 90 ? 30 : x < 160 ? 220 : 120, 0) }
                picture.paint(1) { _, _ in (128, 128) }
            }
            let isUpright = rotation % 180 != 0
            _ = try await Export(Source(url: original), shots: [.init(frames: 0 ..< 3, framing: still)], targetRatio: isUpright ? 9.0 / 16 : 16.0 / 9, size: .maximum).run(to: film)
            let corners = { (url: URL) in
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
                generator.appliesPreferredTrackTransform = true
                let image = try await generator.image(at: .zero).image
                #expect((image.width, image.height) == (isUpright ? 180 : 320, isUpright ? 320 : 180))
                var pixels = [UInt8](repeating: 0, count: 400)
                let context = CGContext(data: &pixels, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 20, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
                context.draw(image, in: CGRect(x: 0, y: 0, width: 20, height: 20))
                return [105, 115, 305, 315].map { pixels[$0] > 160 ? 2 : pixels[$0] > 60 ? 1 : 0 }
            }
            let (shown, made) = (try await corners(original), try await corners(film))
            #expect(Set(shown).count == 3 && made == shown, "\(made), not \(shown)")
        }
    }

    // MARK: Sound

    struct Sync: CustomTestStringConvertible, Sendable {
        var name: String
        var video: TestVideo
        var isAAC = false
        var channels = 1
        var layout: AudioChannelLayoutTag?
        var soundStart = 0.0
        var first = 0
        var handling: Export.SoundHandling { isAAC ? .copied : .encoded }
        var testDescription: String { name }
    }

    private static func cut(_ video: TestVideo, _ shown: Range<Int64>) -> TestVideo {
        var video = video
        video.shown = shown
        return video
    }

    /// Clicks and white pictures at the same time in the Source are at the same time in the film.
    @Test(arguments: [
        Sync(name: "plain", video: .constant((25, 1), timescale: 600, count: 200)),
        Sync(name: "AAC", video: .constant((25, 1), timescale: 600, count: 200), isAAC: true, channels: 2),
        Sync(name: "AAC, Range", video: .constant((30000, 1001), timescale: 30000, count: 200), isAAC: true, channels: 2, first: 37),
        Sync(name: "late sound, Range", video: .constant((25, 1), timescale: 600, count: 200), soundStart: 1.234, first: 11),
        Sync(name: "late AAC", video: .constant((25, 1), timescale: 600, count: 200), isAAC: true, soundStart: 1.234),
        Sync(name: "starts inside a picture", video: cut(.constant((24000, 1001), timescale: 24000, count: 200), 10 * 1001 + 700 ..< 190 * 1001 + 300), first: 20),
        Sync(name: "AAC, starts inside a picture", video: cut(.constant((24000, 1001), timescale: 24000, count: 200), 10 * 1001 + 700 ..< 190 * 1001 + 300), isAAC: true, channels: 2, first: 20),
        Sync(name: "late sound without a name, Range", video: .constant((25, 1), timescale: 600, count: 200), layout: kAudioChannelLayoutTag_DiscreteInOrder | 1, soundStart: 1.234, first: 11),
        Sync(name: "sound without a name, starts inside a picture", video: cut(.constant((24000, 1001), timescale: 24000, count: 200), 10 * 1001 + 700 ..< 190 * 1001 + 300), channels: 4, layout: kAudioChannelLayoutTag_DiscreteInOrder | 4, first: 20),
        Sync(name: "variable", video: uneven(300), first: 9),
        Sync(name: "variable, AAC", video: uneven(300), isAAC: true, channels: 2, first: 9),
        Sync(name: "long, AAC", video: .constant((60000, 1001), timescale: 60000, count: 2400), isAAC: true, channels: 2, first: 601),
    ]) func soundAndPictureStayTogether(_ sync: Sync) async throws {
        try await withTemporaryFolder { folder in
            let (original, film) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
            let video = sync.video, count = video.count
            let start = { Double(video.ticks[$0]) / Double(video.timescale) }
            // Every 30 pictures or so, not evenly, and close to the end.
            let marked = Set(stride(from: 45, to: count - 25, by: 31)).union([count - 14]).filter { start($0) > sync.soundStart + 0.05 }
            let clicks = marked.map(start).sorted()
            var recipe = TestFilm(video: video)
            (recipe.width, recipe.height) = (160, 90)
            recipe.sounds = [.init(start: sync.soundStart, end: start(count), channels: sync.channels, isAAC: sync.isAAC, layout: sync.layout) { time, _ in
                guard let click = clicks.last(where: { $0 <= time + 1e-6 }), time - click < 0.01 else { return 0 }
                return 0.9 * cos((time - click) * 1000 * 2 * .pi)
            }]
            try await recipe.write(to: original) { number, picture in picture.fill(marked.contains(number) ? 220 : 40, 128, 128) }

            let source = try await Source(url: original)
            let length = source.timeline.length
            let export = try Export(source, shots: [.init(frames: sync.first ..< length, framing: still)], targetRatio: 16.0 / 9, size: .maximum)
            #expect(try await export.run(to: film).sound == sync.handling)

            let made = try await Source(url: film), rate = made.timeline.rate.framesPerSecond
            var (flashes, wasLight) = ([Double](), false)
            for try await frame in made.frames() {
                let isLight = frame.pixelBuffer.values(0)[80, 45] > 130
                if isLight, !wasLight { flashes.append(Double(frame.number) / rate) }
                wasLight = isLight
            }
            let heard = try await Heard(film).clicks
            try #require(heard.count == flashes.count && heard.count >= 4, "heard \(heard), seen \(flashes)")
            let off = zip(heard, flashes).map { $0 - $1 }
            print("\(sync.name): sound is \(off.min()! * 1000) to \(off.max()! * 1000) ms late, a frame lasts \(1000 / rate) ms")
            #expect(off.allSatisfy { abs($0) < 1 / rate })
            // At a constant rate every picture sits on its frame, so there the sound has to as well.
            if made.timeline.isConstant, source.timeline.isConstant { #expect(off.allSatisfy { abs($0) < 0.003 }) }
            // Nothing after the last frame.
            let sound = try #require(made.facts.sound)
            #expect(sound.start.cmTime >= .zero && (sound.start.cmTime + sound.duration.cmTime).seconds <= Double(made.timeline.length) / rate + 0.001)
        }
    }

    private func export(_ sounds: [TestFilm.Sound], _ body: (Export.SoundHandling, URL) async throws -> Void) async throws {
        try await withTemporaryFolder { folder in
            let (original, film) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
            var recipe = TestFilm(video: .constant((25, 1), timescale: 600, count: 60))
            recipe.sounds = sounds
            try await recipe.write(to: original) { _, picture in picture.fill(100, 128, 128) }
            let source = try await Source(url: original)
            try await body(Export(source, shots: [.init(frames: 0 ..< 60, framing: still)], targetRatio: 1, size: .maximum).run(to: film).sound, film)
        }
    }

    private func tone(_ frequency: Double, _ strength: Double = 0.4) -> (Double, Int) -> Double {
        { time, _ in strength * sin(time * frequency * 2 * .pi) }
    }

    @Test func noSound() async throws {
        try await export([]) { handling, film in
            let tracks = try await AVURLAsset(url: film).loadTracks(withMediaType: .audio)
            #expect(handling == .none && tracks.isEmpty)
        }
        // There is some, but it ends before the part that is exported.
        try await withTemporaryFolder { folder in
            let (original, film) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
            try await TestFilm(video: .constant((25, 1), timescale: 600, count: 60), sounds: [.init(end: 1, value: tone(440))])
                .write(to: original) { _, picture in picture.fill(100, 128, 128) }
            #expect(try await Export(Source(url: original), shots: [.init(frames: 30 ..< 60, framing: still)], targetRatio: 1, size: .maximum).run(to: film).sound == .none)
        }
    }

    /// All tracks that a player plays are in the film, and none that it leaves out.
    @Test func severalTracks() async throws {
        try await export([
            .init(end: 2.4, value: tone(440)), .init(end: 2.4, value: tone(1000)), .init(end: 2.4, isEnabled: false, value: tone(3000)),
        ]) { handling, film in
            let tracks = try await AVURLAsset(url: film).loadTracks(withMediaType: .audio)
            #expect(handling == .encoded && tracks.count == 1)
            let heard = try await Heard(film), found = [440, 1000, 3000].map { heard.strength(of: $0, in: 0) }
            print("tracks: \(heard.channels.count) channels, \(found)")
            #expect(heard.channels.count == 2)
            #expect(found[0] > 0.1 && found[1] > 0.1 && found[2] < 0.01)
        }
    }

    /// Channels with a name are mixed: centre and surround go to both sides or to theirs. Nobody knows what the others
    /// are, so the first two stay, as they are.
    @Test(arguments: [(6, kAudioChannelLayoutTag_MPEG_5_1_A, true), (4, kAudioChannelLayoutTag_DiscreteInOrder | 4, false), (4, 0, false)])
    func manyChannelsBecomeTwo(_ channels: Int, _ layout: AudioChannelLayoutTag, _ isMixed: Bool) async throws {
        let frequencies = [440.0, 1000, 2000, 3000, 4000, 5000]
        try await export([.init(end: 2.4, channels: channels, layout: layout) { time, channel in 0.2 * sin(time * frequencies[channel] * 2 * .pi) }]) { handling, film in
            #expect(handling == .encoded)
            let heard = try await Heard(film)
            try #require(heard.channels.count == 2)
            let found = heard.channels.indices.map { channel in frequencies.map { heard.strength(of: $0, in: channel) > 0.05 } }
            #expect(found[0] == [true, false, isMixed, false, isMixed, false] && found[1] == [false, true, isMixed, false, false, isMixed], "\(found)")
        }
    }

    /// What a track holds and where it is heard. The name is that of the film.
    struct Nameless: Sendable, CustomTestStringConvertible {
        var testDescription: String
        /// Number of channels and what they are.
        var tracks: [(channels: Int, layout: AudioChannelLayoutTag?)]
        /// The channels of all tracks, one after the other, that are heard on each side.
        var left: [Int], right: [Int]
    }

    /// Nothing falls silent or to one side because a recorder did not name a channel.
    @Test(arguments: [
        Nameless(testDescription: "one", tracks: [(1, kAudioChannelLayoutTag_DiscreteInOrder | 1)], left: [0], right: [0]),
        Nameless(testDescription: "one of an unknown kind", tracks: [(1, kAudioChannelLayoutTag_Unknown | 1)], left: [0], right: [0]),
        Nameless(testDescription: "one each in two tracks", tracks: [(1, kAudioChannelLayoutTag_DiscreteInOrder | 1), (1, kAudioChannelLayoutTag_DiscreteInOrder | 1)], left: [0, 1], right: [0, 1]),
        Nameless(testDescription: "one next to stereo", tracks: [(2, nil), (1, kAudioChannelLayoutTag_DiscreteInOrder | 1)], left: [0, 2], right: [1, 2]),
        Nameless(testDescription: "one next to mono", tracks: [(1, nil), (1, kAudioChannelLayoutTag_DiscreteInOrder | 1)], left: [0, 1], right: [0, 1]),
        Nameless(testDescription: "two", tracks: [(2, kAudioChannelLayoutTag_DiscreteInOrder | 2)], left: [0], right: [1]),
        Nameless(testDescription: "four next to stereo", tracks: [(2, nil), (4, kAudioChannelLayoutTag_DiscreteInOrder | 4)], left: [0, 2], right: [1, 3]),
        Nameless(testDescription: "four next to one", tracks: [(1, kAudioChannelLayoutTag_DiscreteInOrder | 1), (4, kAudioChannelLayoutTag_DiscreteInOrder | 4)], left: [0, 1], right: [0, 2]),
        Nameless(testDescription: "one next to 5.1", tracks: [(6, kAudioChannelLayoutTag_MPEG_5_1_A), (1, kAudioChannelLayoutTag_DiscreteInOrder | 1)], left: [0, 2, 4, 6], right: [1, 2, 5, 6]),
    ]) func channelsWithoutANameAreHeard(_ film: Nameless) async throws {
        let frequencies = [440.0, 1000, 2000, 3000, 4000, 5000, 6000]
        var sounds: [TestFilm.Sound] = [], count = 0
        for track in film.tracks {
            let first = count
            sounds.append(.init(end: 2.4, channels: track.channels, layout: track.layout) { time, channel in 0.12 * sin(time * frequencies[first + channel] * 2 * .pi) })
            count += track.channels
        }
        try await export(sounds) { handling, url in
            #expect(handling == .encoded)
            let heard = try await Heard(url), found = heard.channels.indices.map { side in frequencies.map { heard.strength(of: $0, in: side) } }
            print("\(film.testDescription): \(found.map { $0.map { ($0 * 100).rounded() / 100 } })")
            // One channel is played on both sides.
            try #require(found.count == (count == 1 ? 1 : 2))
            for (side, expected) in zip([found.first!, found.last!], [film.left, film.right]) {
                #expect(frequencies.indices.allSatisfy { expected.contains($0) ? (0.05 ... 0.15).contains(side[$0]) : side[$0] < 0.01 }, "\(found)")
            }
        }
    }

    @Test func aCopyIsTheSameSound() async throws {
        try await export([.init(end: 2.4, isAAC: true, value: tone(440))]) { handling, film in
            #expect(handling == .copied)
            let found = try await Heard(film).strength(of: 440, in: 0)
            #expect(abs(found - 0.4) < 0.03)
        }
    }

    // MARK: Size and encoder

    @Test func sizes() throws {
        var facts = try facts(3840, 2160)
        let pixels = { (ratio: Double, size: Export.Size) in
            let pixels = Export.pixels(facts, ratio, size)
            return [pixels.width, pixels.height]
        }
        #expect(pixels(9.0 / 16, .social) == [1080, 1920] && pixels(4.0 / 5, .social) == [1080, 1350])
        #expect(pixels(1, .social) == [1080, 1080] && pixels(16.0 / 9, .social) == [1920, 1080])
        // 1215 pixels are not even.
        #expect(pixels(9.0 / 16, .maximum) == [1214, 2160] && pixels(1, .maximum) == [2160, 2160] && pixels(16.0 / 9, .maximum) == [3840, 2160])
        (facts.width, facts.height) = (5952, 3968)
        #expect(pixels(9.0 / 16, .maximum) == [2232, 3968] && pixels(4.0 / 5, .maximum) == [3174, 3968])
        facts.rotation = 90
        #expect(pixels(9.0 / 16, .maximum) == [3348, 5952])
        // Pixels become square.
        (facts.width, facts.height, facts.pixelWidth, facts.pixelHeight, facts.rotation) = (1440, 1080, 4, 3, 0)
        #expect(pixels(16.0 / 9, .maximum) == [1920, 1080])

        #expect(Export.fitsH264(2160, 3840, FrameRate(60)) && !Export.fitsH264(2160, 3840, FrameRate(120)))
        #expect(Export.fitsH264(2232, 3968, FrameRate(30)) && !Export.fitsH264(3348, 5952, FrameRate(24)))
    }

    /// The film has square pixels, so it is not distorted although its sides are even.
    @Test func aPixelStaysAPixel() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 5).use { url in
            let export = try await Export(Source(url: url), shots: [.init(frames: 0 ..< 5, framing: still)], targetRatio: 9.0 / 16, size: .maximum)
            #expect((export.width, export.height) == (100, 180))
            let crop = export.formula.crop(still.path, zoom: 1, at: 0, of: 5)
            #expect(abs(crop.w * 320 - 100) < 1e-9 && abs(crop.h * 180 - 180) < 1e-9)
        }
    }

    @Test func whatCannotBeEncodedIsRefusedAtOnce() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 5).use { url in
            let export = try await Export(Source(url: url), shots: [.init(frames: 0 ..< 5, framing: still)], targetRatio: 0.02)
            #expect((export.width, export.height, export.codec) == (1080, 54000, .hevc))
            let film = url.deletingLastPathComponent().appendingPathComponent("film.mp4")
            await #expect { try await export.run(to: film) { _ in Issue.record("it started") } } throws: {
                if case ExportError.notEncodable(.hevc, width: 1080, height: 54000) = $0 { true } else { false }
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) == ["test.mov"])
        }
    }

    @Test func shotsHaveToFit() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 50).use { url in
            let source = try await Source(url: url)
            for ranges in [[], [0 ..< 51], [0 ..< 10, 11 ..< 20], [0 ..< 10, 10 ..< 10, 10 ..< 20], [10 ..< 20, 0 ..< 10], [-1 ..< 4]] {
                #expect(throws: ExportError.self) { try Export(source, shots: ranges.map { .init(frames: $0, framing: still) }, targetRatio: 1) }
            }
        }
    }

    // MARK: Interruptions

    /// However the path is written, the Source is not replaced, and it is not taken for a draft either.
    @Test func theSourceIsNeverOverwritten() async throws {
        try await withTemporaryFolder { folder in
            let files = FileManager.default, original = folder.appendingPathComponent("film.draft.mp4")
            try await TestFilm(video: .constant((25, 1), timescale: 600, count: 10)).write(to: original) { _, picture in picture.fill(100, 128, 128) }
            let before = try Data(contentsOf: original)
            try files.createSymbolicLink(at: folder.appendingPathComponent("link.mp4"), withDestinationURL: original)
            try files.createSymbolicLink(at: folder.appendingPathComponent("folder"), withDestinationURL: folder)
            try files.createDirectory(at: folder.appendingPathComponent("below"), withIntermediateDirectories: false)
            try files.linkItem(at: original, to: folder.appendingPathComponent("hard.mp4"))
            let names = try files.contentsOfDirectory(atPath: folder.path).sorted()
            let export = try Export(await Source(url: original), shots: [.init(frames: 0 ..< 10, framing: still)], targetRatio: 1, size: .maximum)
            var paths = ["film.draft.mp4", "film.mp4", "link.mp4", "hard.mp4", "folder/film.draft.mp4", "below/../film.draft.mp4"]
            // Only if the disk does not tell them apart.
            if files.fileExists(atPath: folder.appendingPathComponent("FILM.DRAFT.MP4").path) { paths.append("FILM.DRAFT.MP4") }
            for path in paths {
                await #expect("\(path)") { try await export.run(to: folder.appendingPathComponent(path)) } throws: {
                    if case ExportError.overwritesSource = $0 { true } else { false }
                }
                #expect(try Data(contentsOf: original) == before && files.contentsOfDirectory(atPath: folder.path).sorted() == names, "\(path)")
            }
        }
    }

    @Test(arguments: [1, 60, 100]) func cancellingLeavesNothing(_ frame: Int) async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 100)
        video.soundStart = 0
        try await video.use { url in
            let folder = url.deletingLastPathComponent(), film = folder.appendingPathComponent("film.mp4")
            try Data("the film before".utf8).write(to: film)
            let export = try await Export(Source(url: url), shots: [.init(frames: 0 ..< 100, framing: still)], targetRatio: 9.0 / 16)
            let task = Task { try await export.run(to: film) { if $0 == frame { withUnsafeCurrentTask { $0?.cancel() } } } }
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["film.mp4", "test.mov"])
            #expect(try Data(contentsOf: film) == Data("the film before".utf8))
            // And then it works.
            _ = try await export.run(to: film)
            #expect(try await Source(url: film).timeline.length == 100)
        }
    }

    @Test func aFullDisk() async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 100)
        video.scenes = [Scene(length: .max, disturbances: [.noise])]
        try await video.use { url in
            let export = try await Export(Source(url: url), shots: [.init(frames: 0 ..< 100, framing: still)], targetRatio: 9.0 / 16)
            try await withSmallDisk(megabytes: 24) { disk in
                let film = disk.appendingPathComponent("film.mp4"), filler = disk.appendingPathComponent("filler")
                // Asked anew each time: a URL remembers what it was told.
                let free = { @Sendable in (try? URL(fileURLWithPath: disk.path).resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity) ?? 0 }
                let files = { try FileManager.default.contentsOfDirectory(atPath: disk.path).filter { !$0.hasPrefix(".") } }
                try #require(free() > export.bytesNeeded)
                // It becomes full on the way.
                await #expect {
                    try await export.run(to: film) { if $0 == 10 { try? Data(count: free() - 300_000).write(to: filler) } }
                } throws: { if case ExportError.diskFull = $0 { true } else { false } }
                #expect(try files() == ["filler"])
                // It is too full from the start.
                await #expect { try await export.run(to: film) { _ in Issue.record("it started") } } throws: {
                    if case ExportError.notEnoughSpace = $0 { true } else { false }
                }
                #expect(try files() == ["filler"])
            }
        }
    }

    @Test func aLongFilmTakesNoMoreMemory() async throws {
        var video = TestVideo.constant((30, 1), timescale: 600, count: 2000)
        video.soundStart = 0
        try await video.use { url in
            let source = try await Source(url: url)
            let path = CropPath(start: KeyCrop(cx: 0.2, cy: 0.5, s: 1), end: KeyCrop(cx: 0.8, cy: 0.5, s: 0.7))
            let export = try Export(source, shots: [.init(frames: 0 ..< 2000, framing: Framing(path: path))], targetRatio: 1, size: .maximum)
            let used = Mutex<[Int]>([])
            _ = try await export.run(to: url.deletingLastPathComponent().appendingPathComponent("film.mp4")) { done in
                if done.isMultiple(of: 200) { used.withLock { $0.append(footprint()) } }
            }
            let megabytes = used.withLock { $0.map { $0 / 1_000_000 } }
            print("memory in MB every 200 frames: \(megabytes)")
            // A picture that stayed each time would be 100 MB.
            #expect(megabytes.last! - megabytes[1] < 30)
        }
    }
}

/// Memory of this process as the system counts it.
private func footprint() -> Int {
    var info = rusage_info_v4()
    withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { _ = proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    return Int(info.ri_phys_footprint)
}
