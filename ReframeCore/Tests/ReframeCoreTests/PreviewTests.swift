// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Foundation
import Testing
@testable import ReframeCore

private let clocks = [FrameRate(24000, 1001), FrameRate(24), FrameRate(25), FrameRate(30000, 1001), FrameRate(30), FrameRate(50), FrameRate(60000, 1001), FrameRate(60), FrameRate(120)]

@Test(arguments: clocks) func aTimeLeadsToItsFrame(_ rate: FrameRate) {
    let clock = PreviewClock(range: 1000 ..< 1_300_000, rate: rate)
    for frame in Array(1000 ..< 1400) + Array(1_299_600 ..< 1_300_000) {
        #expect(clock.frame(at: clock.time(of: frame)) == frame && clock.frame(at: clock.middle(of: frame)) == frame)
        // The usual time bases, rounded down and up.
        for timescale in [600, 1000, 90000] as [Int32] {
            for method in [CMTimeRoundingMethod.roundTowardZero, .roundAwayFromZero] {
                #expect(clock.frame(at: CMTimeConvertScale(clock.time(of: frame), timescale: timescale, method: method)) == frame)
            }
        }
    }
    #expect(clock.frame(at: CMTime(value: -5, timescale: 1)) == 1000 && clock.frame(at: clock.time(of: 1_300_001)) == 1_299_999)
}

@MainActor private extension PreviewPlayer {
    /// Asks as often as a screen until the body has seen enough.
    func watch(_ isEnough: (PreviewPicture) -> Bool) async throws {
        let start = ContinuousClock.now
        while ContinuousClock.now - start < .seconds(20) {
            if let picture = nextPicture(at: CACurrentMediaTime()), isEnough(picture) { return }
            try await Task.sleep(for: .milliseconds(4))
        }
        Issue.record("stopped at \(frame), playing: \(isPlaying), broken: \(isBroken)")
    }

    /// The picture that is there in the end.
    func picture(of wish: Int) async throws -> PreviewPicture? {
        var result: PreviewPicture?
        show(wish)
        try await watch { result = $0; return $0.frame == wish }
        return result
    }
}

private extension TestVideo {
    /// Runs the pass over a part of the video.
    func preview(_ range: Range<Int>, _ body: @MainActor (Source, PreviewFilm) async throws -> Void) async throws {
        try await use { url in
            let (source, folder) = (try await Source(url: url), url.deletingLastPathComponent().appendingPathComponent("proxy"))
            _ = try await ProxyPass(source, range: range, folder: folder).run()
            try await body(source, PreviewFilm(source, range: range, proxy: folder))
        }
    }
}

extension FrameSourceTests {
    @Suite(.serialized, .timeLimit(.minutes(3)), .needs(.metal)) struct Preview {
        /// Around the borders of the pieces, one after the other and with wishes that come too fast.
        @Test(arguments: [
            TestVideo.constant((25, 1), timescale: 600, count: 700), .constant((30000, 1001), timescale: 600, count: 700),
            .constant((24000, 1001), timescale: 24000, count: 700),
        ]) func theFrameThatIsAskedFor(_ video: TestVideo) async throws {
            try await video.preview(7 ..< 690) { _, film in
                let player = PreviewPlayer(film, at: 500)
                #expect(player.frame == 500)
                var first: PreviewPicture?
                try await player.watch { first = $0; return true }
                #expect(first?.frame == 500 && NumberStrip.read(first!.buffer) == 500)
                for frame in [7, 8, 306, 307, 306, 308, 606, 607, 689, 688, 7, 400] {
                    let picture = try await player.picture(of: frame)
                    #expect(picture.map { NumberStrip.read($0.buffer) } == frame && player.frame == frame)
                }
                for frame in stride(from: 290, to: 320, by: 1) {
                    player.show(frame)
                    try await Task.sleep(for: .milliseconds(3))
                    if let picture = player.nextPicture(at: CACurrentMediaTime()) { #expect(NumberStrip.read(picture.buffer) == picture.frame) }
                    #expect(player.frame == frame)
                }
                #expect(try await player.picture(of: 320).map { NumberStrip.read($0.buffer) } == 320)
                // There is nothing left to do, so the screen may rest.
                let start = ContinuousClock.now
                while player.isWorking, ContinuousClock.now - start < .seconds(5) { try await Task.sleep(for: .milliseconds(2)) }
                #expect(!player.isWorking)
                player.show(5000)
                #expect(player.frame == 689)
                player.close()
            }
        }

        @Test func playing() async throws {
            var video = TestVideo.constant((30000, 1001), timescale: 90000, count: 420)
            video.soundStart = 0
            try await video.preview(20 ..< 380) { _, film in
                let player = PreviewPlayer(film, at: 300)
                _ = try await player.picture(of: 301)
                player.play()
                var seen: [Int] = []
                try await player.watch { picture in
                    #expect(NumberStrip.read(picture.buffer) == picture.frame)
                    #expect(player.frame == picture.frame)
                    seen.append(picture.frame)
                    return picture.frame >= 340
                }
                #expect(seen == seen.sorted() && seen.count > 10, "\(seen)")
                player.pause()
                #expect(!player.isPlaying && player.frame == seen.last)
                #expect(try await player.picture(of: 377)?.frame == 377)

                // To the end, and then from the start.
                player.play()
                try await player.watch { $0.frame == 379 }
                let start = ContinuousClock.now
                while player.isPlaying, ContinuousClock.now - start < .seconds(5) {
                    _ = player.nextPicture(at: CACurrentMediaTime())
                    try await Task.sleep(for: .milliseconds(4))
                }
                #expect(!player.isPlaying && player.frame == 379)
                player.play()
                try await player.watch { $0.frame < 40 }
                #expect(player.isPlaying)

                // Six frames across the border of two pieces, again and again.
                player.repeated = 317 ..< 323
                var (rounds, last) = (0, 0)
                try await player.watch { picture in
                    #expect((317 ..< 323).contains(picture.frame) && NumberStrip.read(picture.buffer) == picture.frame)
                    if picture.frame < last { rounds += 1 }
                    last = picture.frame
                    return rounds == 3
                }
                // Far from the end of the film: it goes back at the end of the Shot and does not run on unseen.
                player.repeated = 30 ..< 36
                (rounds, last) = (0, 0)
                try await player.watch { picture in
                    #expect((30 ..< 36).contains(picture.frame))
                    if picture.frame < last { rounds += 1 }
                    last = picture.frame
                    return rounds == 3
                }
                player.repeated = 317 ..< 323
                player.reload()
                #expect(!player.isPlaying && (317 ..< 323).contains(player.frame))
                try await player.watch { _ in true }
                player.close()
                #expect(player.nextPicture(at: CACurrentMediaTime()) == nil && !player.isWorking)
            }
        }

        /// The sound starts where the Range does, also if the track of the Source starts elsewhere.
        @Test(arguments: [false, true]) func soundAndPicturesStartTogether(_ isLate: Bool) async throws {
            try await withTemporaryFolder { folder in
                let (url, proxy) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("proxy"))
                let click = { (time: Double, _: Int) in abs(time - 4) < 0.005 || abs(time - 6) < 0.005 ? 0.9 : 0 }
                let film = TestFilm(video: .constant((25, 1), timescale: 600, count: 200), sounds: [.init(start: isLate ? 3 : 0, end: 8, value: click)])
                try await film.write(to: url) { _, picture in picture.fill(100, 128, 128) }
                let source = try await Source(url: url)
                _ = try await ProxyPass(source, range: 50 ..< 190, folder: proxy).run()
                let clicks = try await Heard(PreviewFilm(source, range: 50 ..< 190, proxy: proxy).asset).clicks
                #expect(clicks.count == 2 && zip(clicks, [2 - 0.005, 4 - 0.005]).allSatisfy { abs($0 - $1) < 0.001 }, "\(clicks)")
            }
        }

        @Test func aPieceIsMissing() async throws {
            try await TestVideo.constant((25, 1), timescale: 600, count: 320).preview(0 ..< 320) { source, _ in
                let proxy = source.asset.url.deletingLastPathComponent().appendingPathComponent("proxy")
                try FileManager.default.removeItem(at: ProxyFolder(url: proxy).film(1))
                await #expect(throws: (any Error).self) { try await PreviewFilm(source, range: 0 ..< 320, proxy: proxy) }
            }
        }

        /// What is drawn from the picture of the player is the picture of the film, right up to every Cut. The pictures
        /// carry numbers, so one frame or one Crop too early or too late is far more than the encoders change.
        /// Every Mode, in a ratio of its own for every way the Source may lie.
        @Test(.needs(.h264), arguments: [(0, TargetRatio(1, 1)!), (90, .portrait), (180, TargetRatio(4, 5)!)]) func theFilmLooksLikeThePreview(_ rotation: Int, _ ratio: TargetRatio) async throws {
            var video = TestVideo.constant((30000, 1001), timescale: 600, count: 360)
            (video.width, video.height, video.rotation) = (rotation == 90 ? 180 : 480, rotation == 90 ? 480 : 180, rotation)
            video.scenes = (0 ..< 9).map { Scene(length: 40, look: $0 % 4 + 1, objects: .fast) }
            try await video.preview(20 ..< 340) { source, film in
                var project = Project(
                    name: "", fileExtension: "mov", source: source.facts,
                    timeline: .init(rate: source.timeline.rate, isConstant: true, length: source.timeline.length, zero: MediaTime(source.timeline.zero)), targetRatio: ratio
                )
                project.startSearch(in: 20 ..< 340)
                project.finishSearch(cuts: [80, 81, 200, 320])
                let formula = project.formula
                project.shots = project.shots.zoomed(0, to: 1.5).dragged(0, x: -0.3, y: 0, with: formula).dragged(1, x: 0.3, y: 0, with: formula)
                    .zoomed(2, to: 1.3).dragged(2, x: 0.3, y: 0.1, with: formula).dragged(4, x: -0.2, y: 0, with: formula)
                let path = CropPath(start: KeyCrop(cx: 0.2, cy: 0.5, s: 1), end: KeyCrop(cx: 0.8, cy: 0.5, s: 0.8))
                // It stands still up to frame 215 and from 300 on.
                let timing = MovementTiming(first: 215, last: 300, curve: rotation == 0 ? .soft : .linear)
                project.shots = project.shots.withFraming(Framing(path: path, timing: timing), in: .movement, at: 3)
                project.shots = project.shots.suggested(Framing(path: CropPath(still: KeyCrop(cx: 0.3, cy: 0.5, s: 1))), at: 4)
                #expect(Set(project.shots.map(\.mode)) == Set(Mode.allCases))

                let url = source.asset.url.deletingLastPathComponent().appendingPathComponent("film.mp4")
                let export = try Export(source, project, size: .maximum, codec: .h264)
                #expect(project.film(.maximum) == .init(width: export.width, height: export.height, fitsH264: true))
                _ = try await export.run(to: url)
                let around = [20, 21, 78, 79, 80, 81, 82, 138, 198, 199, 200, 201, 214, 216, 230, 260, 299, 301, 318, 319, 320, 321, 339]
                var exported: [Int: Values] = [:]
                for try await frame in try await Source(url: url).frames() where around.contains(frame.number + 20) {
                    exported[frame.number + 20] = frame.pixelBuffer.values(0)
                }

                let player = PreviewPlayer(film)
                let drawing = try PictureDrawing(film.facts, to: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                var (worst, compared) = (0.0, 0)
                for frame in around.dropFirst() {
                    let picture = try #require(try await player.picture(of: frame))
                    let result = makePicture(export.width, export.height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                    try drawing.draw(picture.buffer, project.crop(at: picture.frame), into: result)
                    let difference = result.values(0).difference(to: exported[frame]!)
                    worst = max(worst, difference)
                    #expect(difference < 5, "frame \(frame)")
                    // Not every Crop holds something that moves.
                    guard let next = exported[frame + 1], next.difference(to: exported[frame]!) > 3 else { continue }
                    compared += 1
                    #expect(result.values(0).difference(to: next) > 2 * difference, "frame \(frame) looks like the next one")
                }
                #expect(compared >= 8)
                print("preview and film differ by \(worst) codes at most")
                player.close()
            }
        }

        @Test func aStillPicture() async throws {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 330)
            video.rotation = 90
            try await video.preview(10 ..< 330) { _, film in
                let image = try await film.still(at: 312, longSide: 160)
                #expect((image.width, image.height) == (90, 160))
            }
        }
    }
}

private extension Values {
    /// On average, in codes.
    func difference(to other: Values) -> Double { zip(codes, other.codes).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(codes.count) }
}

extension PictureDrawingTests {
    /// Known colours come out as RGB, and every pixel is the one of the export.
    @Test func theScreenShowsTheSamePicture() throws {
        let facts = try facts(200, 120, chromaLocation: "Left")
        let video = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let (picture, result) = (makePicture(200, 120, video), makePicture(90, 160, video))
        // Black, white, and the three colours of Rec.709 at 75 %.
        let bars: [(y: Double, cb: Double, cr: Double, rgb: [Double])] = [
            (16, 128, 128, [0, 0, 0]), (235, 128, 128, [255, 255, 255]), (51, 109, 212, [191, 0, 0]), (133, 63, 52, [0, 191, 0]), (28, 212, 120, [0, 0, 191]),
        ]
        picture.paint(0) { x, _ in (bars[x / 40].y, 0) }
        picture.paint(1) { x, _ in (bars[x / 20].cb, bars[x / 20].cr) }
        let screen = try PictureDrawing(forScreen: facts)
        let texture = try #require(screen.device.makeTexture(descriptor: {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 200, height: 120, mipmapped: false)
            (descriptor.usage, descriptor.storageMode) = ([.shaderWrite, .shaderRead], .shared)
            return descriptor
        }()))
        let read = { (texture: any MTLTexture) in
            var bytes = [UInt8](repeating: 0, count: 4 * texture.width * texture.height)
            texture.getBytes(&bytes, bytesPerRow: 4 * texture.width, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
            return bytes
        }
        try screen.draw(picture, everything, onto: texture)
        let bytes = read(texture)
        for (index, bar) in bars.enumerated() {
            let pixel = 4 * (60 * 200 + index * 40 + 20)
            #expect((0 ..< 3).allSatisfy { abs(Double(bytes[pixel + 2 - $0]) - bar.rgb[$0]) <= 2 } && bytes[pixel + 3] == 255, "\(bytes[pixel ..< pixel + 4]) for \(bar.rgb)")
        }

        // Grey only: brightness is then the same in both.
        picture.paint(0) { x, y in (16 + 219 * (0.5 + 0.5 * sin(Double(x) / 7) * cos(Double(y) / 9)), 0) }
        picture.paint(1) { _, _ in (128, 128) }
        for (rotation, isMirrored) in [(0, false), (90, false), (180, true), (270, true)] {
            var turned = facts
            (turned.rotation, turned.isMirrored) = (rotation, isMirrored)
            let crop = Crop(cx: 0.45, cy: 0.55, w: 0.4, h: 0.7)
            try PictureDrawing(turned, to: video).draw(picture, crop, into: result)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 90, height: 160, mipmapped: false)
            (descriptor.usage, descriptor.storageMode) = ([.shaderWrite, .shaderRead], .shared)
            let small = try #require(screen.device.makeTexture(descriptor: descriptor))
            try PictureDrawing(forScreen: turned).draw(picture, crop, onto: small)
            let bytes = read(small), values = result.values(0)
            let worst = (0 ..< 90 * 160).map { abs(Double(bytes[4 * $0 + 1]) - (values.codes[$0] - 16) / 219 * 255) }.max()!
            #expect(worst <= 1.2, "turned by \(rotation): \(worst)")
        }
    }
}

struct FingersTests {
    private typealias Point = Fingers.Point

    @Test func oneFingerMoves() {
        var fingers = Fingers()
        fingers.down(1, at: Point(x: 100, y: 100), time: 0)
        #expect(fingers.move(1, to: Point(x: 103, y: 103)) == nil)
        #expect(!fingers.isActive)
        #expect(fingers.move(1, to: Point(x: 110, y: 92)) == .init(x: 10, y: -8, scale: 1))
        // Back over the start is a way, too.
        #expect(fingers.move(1, to: Point(x: 100, y: 101)) == .init(x: 0, y: 1, scale: 1))
        #expect(fingers.isActive && !fingers.isZooming)
        #expect(fingers.up(1, time: 1) == .ofGesture)
        #expect(!fingers.isActive)
        #expect(fingers.up(1, time: 1) == nil)
    }

    @Test func twoFingersZoomAndKeepTheWay() {
        var fingers = Fingers()
        fingers.down(1, at: Point(x: 100, y: 100), time: 0)
        _ = fingers.move(1, to: Point(x: 120, y: 100))
        fingers.down(2, at: Point(x: 220, y: 100), time: 0.1)
        #expect(fingers.isActive)
        fingers.down(3, at: Point(x: 0, y: 0), time: 0.1)
        #expect(fingers.move(3, to: Point(x: 50, y: 50)) == nil)
        #expect(fingers.move(2, to: Point(x: 270, y: 100)) == .init(x: 20, y: 0, scale: 1.5))
        #expect(fingers.isZooming)
        // The one that stays a little longer must not make the picture jump.
        #expect(fingers.up(2, time: 1) == nil)
        #expect(fingers.move(1, to: Point(x: 300, y: 300)) == nil)
        // It may come back.
        fingers.down(4, at: Point(x: 300, y: 400), time: 1.1)
        #expect(fingers.move(4, to: Point(x: 300, y: 500)) == .init(x: 20, y: 0, scale: 3))
        #expect(fingers.up(1, time: 2) == nil && fingers.up(4, time: 2) == .ofGesture)
    }

    @Test func oneThumbZooms() {
        var fingers = Fingers()
        fingers.down(1, at: Point(x: 100, y: 100), time: 0)
        #expect(fingers.up(1, time: 0.05) == .tapped)
        fingers.down(2, at: Point(x: 110, y: 105), time: 0.2)
        #expect(fingers.move(2, to: Point(x: 150, y: 107)) == nil)
        let way = fingers.move(2, to: Point(x: 150, y: 265))
        #expect(way.map { $0.x == 0 && abs($0.scale - exp(1)) < 1e-9 } == true && fingers.isZooming)
        #expect(fingers.up(2, time: 1) == .ofGesture)
        // The tap before it is used up.
        fingers.down(3, at: Point(x: 110, y: 105), time: 1.1)
        #expect(fingers.move(3, to: Point(x: 130, y: 105)) == .init(x: 20, y: 0, scale: 1))
        #expect(fingers.up(3, time: 1.2) == .ofGesture)
    }

    @Test(arguments: [(0.2, 5.0, true), (0.5, 5, false), (0.2, 80, false)]) func twoTaps(_ pause: Double, _ distance: Double, _ isDouble: Bool) {
        var fingers = Fingers()
        fingers.down(1, at: Point(x: 100, y: 100), time: 0)
        #expect(fingers.up(1, time: 0) == .tapped)
        fingers.down(1, at: Point(x: 100 + distance, y: 100), time: pause)
        #expect(fingers.up(1, time: pause + 0.1) == (isDouble ? .tappedTwice : .tapped))
    }

    /// A Crop as high as the picture never moves up or down, so only the edge across counts there.
    @Test func atTheEdge() {
        let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: 9.0 / 16, rate: FrameRate(25)), start = formula.crop(Framing.centred.path, zoom: 1, at: 0, of: 1)
        let moved = { (x: Double, y: Double) in
            let framing = Framing.centred.dragged(x: x, y: y, with: formula)
            return formula.crop(framing.path, zoom: framing.zoom, at: 0, of: 1).isHeldBack(from: start, x: x, y: y)
        }
        #expect(!moved(0.2, 0) && !moved(0.1, 0.05) && !moved(0.342, 0) && moved(0.4, 0) && moved(-0.4, 0) && moved(0.05, 0.5))
    }
}

struct EditingTests {
    @Test func whereToLookAfterUndo() {
        let start = ShotList(range: 10 ..< 100, cuts: [40, 70]), formula = Project.sample().formula
        #expect(start.changedShot(since: start, near: 50) == nil)
        let zoomed = start.zoomed(0, to: 2).zoomed(2, to: 2)
        #expect(zoomed.changedShot(since: start, near: 80) == 2 && zoomed.changedShot(since: start, near: 50) == 0)
        let split = start.split(at: 55)
        #expect(split.changedShot(since: start, near: 45) == 1 && split.changedShot(since: start, near: 60) == 2)
        #expect(start.changedShot(since: split, near: 90) == 1)
        #expect(start.allDragged(x: 0.1, y: 0, with: formula).changedShot(since: start, near: 45) == 1)
    }

    @Test func pixelsOfACrop() {
        var project = Project.sample()
        #expect(project.film(.social) == .init(width: 1080, height: 1920, fitsH264: true))
        #expect(project.film(.maximum) == .init(width: 606, height: 1080, fitsH264: true))
        #expect(project.pixelsAcross(project.shots[0]) == 606)
        project.finishSearch(cuts: [])
        project.shots = project.shots.zoomed(0, to: 2)
        #expect(project.pixelsAcross(project.shots[0]) == 304)
        // Free ratios up to 100:1.
        project.targetRatio = TargetRatio(100, 1)!
        #expect(project.film(.maximum).width == 1920 && !project.film(.social).fitsH264)
    }

    @Test func aFrameOutsideHasACropToo() {
        var project = Project.sample()
        project.startSearch(in: 50 ..< 200)
        project.finishSearch(cuts: [100])
        project.shots = project.shots.zoomed(1, to: 2)
        #expect(project.crop(at: 0) == project.crop(at: 50) && project.crop(at: 100).w == project.crop(at: 99).w / 2 && project.crop(at: 5000) == project.crop(at: 199))
    }
}
