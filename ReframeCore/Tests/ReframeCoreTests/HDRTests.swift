// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import CoreGraphics
import Foundation
import Metal
import QuartzCore
import Testing
@testable import ReframeCore

private let hlg = PictureDrawingTests.hlg, pq = PictureDrawingTests.pq
private let tenBit = kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, eightBit = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

/// Light of the display in cd/m² for red, green and blue as they are stored, all in Rec.2020 (BT.2100). HLG as on a display
/// with 1000 cd/m². The other way round than `PictureDrawingTests.codes`.
private func light(_ signal: [Double], isPQ: Bool) -> [Double] {
    if isPQ {
        return signal.map { signal in
            let n = pow(signal, 1 / 78.84375)
            return 10000 * pow(max(n - 0.8359375, 0) / (18.8515625 - 18.6875 * n), 16384.0 / 2610)
        }
    }
    let scene = signal.map { $0 <= 0.5 ? $0 * $0 / 3 : (exp(($0 - 0.55991073) / 0.17883277) + 0.28466892) / 12 }
    let brightness = 0.2627 * scene[0] + 0.678 * scene[1] + 0.0593 * scene[2]
    return scene.map { 1000 * pow(brightness, 0.2) * $0 }
}

private extension Source {
    /// The same film as the Proxy of an HDR Source was before December 2026: Rec.709 in H.264, made by the same routine.
    func inRec709(_ url: URL) async throws -> Source {
        let whole = Export.Shot(frames: 0 ..< timeline.length, framing: .centred)
        _ = try await Export(self, shots: [whole], targetRatio: facts.aspectRatio, size: .maximum, codec: .h264).run(to: url)
        return try await Source(url: url)
    }
}

@MainActor private func withScreen(_ film: PreviewFilm, _ body: @MainActor (CAMetalLayer) throws -> Void) throws {
    try body(PreviewScreen(film).layer)
}

/// The first picture the player hands over.
@MainActor private func withPicture(_ film: PreviewFilm, _ body: @MainActor (CVPixelBuffer) throws -> Void) async throws {
    let player = PreviewPlayer(film)
    defer { player.close() }
    let start = ContinuousClock.now
    while ContinuousClock.now - start < .seconds(20) {
        if let picture = player.nextPicture(at: CACurrentMediaTime()) { return try body(picture.buffer) }
        try await Task.sleep(for: .milliseconds(4))
    }
    Issue.record("no picture")
}

extension FrameSourceTests {
    @Suite(.serialized, .timeLimit(.minutes(5)), .needs(.metal), .needs(.hevc10)) struct HDR {
        /// From the Source through the Proxy and the player to the screen: the light that was filmed comes out, also what is
        /// brighter than the white of the interface.
        @Test(arguments: [hlg, pq]) func theScreenGetsTheLight(_ tags: ColorTags) async throws {
            let fields = [[0.0, 0, 0], [5, 5, 5], [50, 50, 50], [203, 203, 203], [400, 400, 400], [800, 800, 800], [600, 300, 100], [40, 20, 180]]
            let stored = fields.map { PictureDrawingTests.codes($0, isPQ: tags.isPQ) }
            try await withTemporaryFolder { folder in
                let (url, proxy) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("proxy"))
                let recipe = TestFilm(width: 512, height: 288, pixelFormat: tenBit, tags: tags, video: .constant((25, 1), timescale: 600, count: 30))
                try await recipe.write(to: url) { _, picture in
                    picture.paint(0) { x, _ in (stored[x / 64].0, 0) }
                    picture.paint(1) { x, _ in (stored[x / 32].1, stored[x / 32].2) }
                }
                let source = try await Source(url: url)
                let film = try await Source(url: ProxyPass(source, folder: proxy).run().films[0])
                #expect((film.facts.codec, film.facts.bitDepth, film.facts.chroma, film.facts.isFullRange) == ("hvc1", 10, .half, false))
                #expect(film.facts.colorTags == tags && film.facts.isHDR)
                #expect(ProxyFolder(url: proxy).plan(0)?.isHDR == true)
                let keys = try await keyframes(film.asset.url)
                #expect(zip(keys, keys.dropFirst() + [30]).allSatisfy { $1 - $0 <= 13 }, "\(keys)")

                let preview = try await PreviewFilm(source, range: 0 ..< 30, proxy: proxy)
                #expect(preview.facts.colorTags == tags && preview.facts.pixelFormat == tenBit)
                try await withPicture(preview) { picture in
                    #expect(CVPixelBufferGetPixelFormatType(picture) == tenBit)
                    for (field, codes) in stored.enumerated() {
                        let values = [picture.values(0)[field * 64 + 32, 144], picture.values(1)[field * 32 + 16, 72], picture.values(2)[field * 32 + 16, 72]]
                        #expect(zip(values, [codes.0, codes.1, codes.2]).allSatisfy { abs($0 - $1) <= 5 }, "\(fields[field]): \(values), not \(codes)")
                    }
                    try withScreen(preview) { layer in
                        #expect(layer.pixelFormat == .bgr10a2Unorm && layer.wantsExtendedDynamicRangeContent && layer.edrMetadata != nil)
                        let space = try #require(layer.colorspace)
                        #expect(CGColorSpaceUsesITUR_2100TF(space) && CGColorSpaceIsHLGBased(space) == tags.isHLG && CGColorSpaceIsPQBased(space) == tags.isPQ, "\(space)")
                        let drawing = try PictureDrawing(forScreen: preview.facts)
                        let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: layer.pixelFormat, width: 256, height: 144, mipmapped: false)
                        (description.usage, description.storageMode) = ([.shaderWrite, .shaderRead], .shared)
                        let screen = try #require(drawing.device.makeTexture(descriptor: description))
                        try drawing.draw(picture, everything, onto: screen)
                        var pixels = [UInt32](repeating: 0, count: 256 * 144)
                        screen.getBytes(&pixels, bytesPerRow: 4 * 256, from: MTLRegionMake2D(0, 0, 256, 144), mipmapLevel: 0)
                        for (field, expected) in fields.enumerated() {
                            let pixel = pixels[72 * 256 + field * 32 + 16]
                            let shown = light([20, 10, 0].map { Double(pixel >> $0 & 1023) / 1023 }, isPQ: tags.isPQ)
                            print("\(tags.isPQ ? "PQ" : "HLG") \(expected) cd/m²: \(shown.map { ($0 * 10).rounded() / 10 })")
                            #expect(zip(shown, expected).allSatisfy { abs($0 - $1) <= 0.06 * expected.max()! + 0.3 }, "\(shown), not \(expected)")
                        }
                    }
                }
            }
        }

        /// Other films get the same layer as ever.
        @Test func onlyHDRNeedsAnotherLayer() async throws {
            try await TestVideo.constant((25, 1), timescale: 600, count: 10).use { url in
                let (source, proxy) = (try await Source(url: url), url.deletingLastPathComponent().appendingPathComponent("proxy"))
                _ = try await ProxyPass(source, folder: proxy).run()
                let film = try await PreviewFilm(source, range: 0 ..< 10, proxy: proxy)
                try await withScreen(film) { layer in
                    #expect(layer.pixelFormat == .bgra8Unorm && !layer.wantsExtendedDynamicRangeContent && layer.edrMetadata == nil)
                }
                #expect(film.facts.pixelFormat == eightBit && ProxyFolder(url: proxy).plan(0)?.isHDR == nil)
            }
        }

        /// A file may leave out what is clear anyway.
        @Test func hdrWithoutPrimaries() {
            for tags in [hlg, pq] { #expect(ColorTags(transfer: tags.transfer).colorSpace == tags.colorSpace) }
        }

        /// The search gets its small picture from the Proxy instead of the Source now. No cell may be another one for that.
        @Test(arguments: [hlg, pq], [(640, 360), (3840, 2160)]) func theSearchSeesTheSame(_ tags: ColorTags, _ size: (Int, Int)) async throws {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 8)
            (video.width, video.height, video.hdr, video.isNumbered) = (size.0, size.1, tags, false)
            let stills = ["schnitt-a", "k01", "k09", "k16"]
            video.scenes = (0 ..< 4).map { Scene(length: 1, look: $0, objects: .fast) } + stills.map { Scene(length: 1, still: .init(name: $0)) }
            try await video.use { url in
                let source = try await Source(url: url), shape = ProxyShape(source.facts)
                let drawing = try PictureDrawing(source.facts, to: eightBit), before = makePicture(shape.width, shape.height, eightBit)
                let writer = try PieceWriter(url: url.deletingLastPathComponent().appendingPathComponent("film.mov"), facts: source.facts, rate: FrameRate(25), first: 0)
                var (off, sum, count) = (0, 0, 0)
                for try await frame in source.frames() {
                    try drawing.draw(frame.pixelBuffer, everything, into: before)
                    let (old, new) = (try SmallPicture(before), try await writer.append(frame))
                    for (a, b) in zip(old.brightness + old.color, new.brightness + new.color) {
                        let difference = abs(Int(a) - Int(b))
                        (off, sum, count) = (max(off, difference), sum + difference, count + 1)
                    }
                }
                try await writer.finish()
                print("small pictures, \(tags.isPQ ? "PQ" : "HLG") \(size): \(off) of 255 apart at most, \(Double(sum) / Double(count)) on average")
                #expect(off <= 2 && Double(sum) / Double(count) < 0.1)
            }
        }

        /// Fast hands, a flash, a lamp that flickers and a Shot of a few frames, over the border of two pieces.
        ///
        /// The Proxy from before is in Rec.709. A Project with it opens as it was. If its Proxy is made again, for example for
        /// another part, it is in HDR, with the same Cuts, and no piece in Rec.709 stays among the new ones.
        @Test(arguments: [hlg, pq]) func theSameCutsAsInAnOldProxy(_ tags: ColorTags) async throws {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 400)
            (video.hdr, video.isNumbered) = (tags, false)
            video.scenes = [
                Scene(length: 60, look: 1, objects: .fast), Scene(length: 80, look: 2, disturbances: [.flash(at: 40, lasting: 2)]),
                Scene(length: 8, look: 3), Scene(length: 90, look: 4, disturbances: [.flicker]), Scene(length: 62, look: 5, disturbances: [.noise]),
                Scene(length: 60, look: 6, disturbances: [.pan(at: 20, lasting: 4)]), Scene(length: 40, look: 7, disturbances: [.fadeOut(over: 10, black: 10)]),
            ]
            try await video.use { url in
                let (source, folder) = (try await Source(url: url), url.deletingLastPathComponent()), proxy = folder.appendingPathComponent("proxy")
                let before = try await ProxyPass(source.inRec709(folder.appendingPathComponent("before.mp4")), folder: proxy).run()
                let film = try await PreviewFilm(source, range: 0 ..< 400, proxy: proxy)
                #expect(source.facts.isHDR && film.facts.colorTags == .rec709 && film.facts.pixelFormat == eightBit)
                try await withScreen(film) { #expect(!$0.wantsExtendedDynamicRangeContent) }
                #expect(try await film.still(at: 310, longSide: 160).width == 160)

                let (result, start) = try await ProxyPass(source, folder: proxy).runNoting()
                #expect(start == 0)
                #expect(result.films.count == 2)
                for (film, length) in zip(result.films, [300, 100]) {
                    let piece = try await Source(url: film, rate: FrameRate(25))
                    #expect(piece.facts.colorTags == tags && piece.timeline.length == length)
                }
                #expect(result.cuts == [60, 140, 148, 238, 300, 360] && result.cuts == before.cuts, "\(result.cuts), \(before.cuts)")
            }
        }

        /// Faces, two people, something that moves and nothing at all, and what the Shots look like.
        @Test(.needs(.vision), arguments: [hlg, pq]) func theSameSuggestions(_ tags: ColorTags) async throws {
            let scenes = [
                Scene(length: 10, still: .init(name: "schnitt-a")), Scene(length: 30, still: .init(name: "k01")), Scene(length: 30, still: .init(name: "k09")),
                Scene(length: 30, look: 5, objects: .left), Scene(length: 10, look: 3, objects: .none), Scene(length: 50, look: 5, objects: .across),
            ]
            var video = TestVideo.stills(scenes)
            video.hdr = tags
            try await video.use { url in
                let (source, folder) = (try await Source(url: url), url.deletingLastPathComponent())
                let old = try await source.inRec709(folder.appendingPathComponent("before.mp4"))
                let formula = CropFormula(sourceRatio: source.facts.aspectRatio, targetRatio: 9.0 / 16, rate: source.timeline.rate)
                var found: [(cuts: [Int], results: [AutoframeResult], looks: [ShotLook])] = []
                for (name, source) in [("before", old), ("now", source)] {
                    let proxy = folder.appendingPathComponent(name)
                    let cuts = try await ProxyPass(source, folder: proxy).run().cuts, shots = ShotList(range: 0 ..< 160, cuts: cuts).map(\.frames)
                    let autoframes = [Attention.movement, .people].map {
                        Autoframe(proxy: proxy, range: 0 ..< 160, formula: formula, sourceRatio: source.facts.aspectRatio, attention: $0)
                    }
                    var results: [AutoframeResult] = []
                    for autoframe in autoframes { results.append(try await autoframe.run(shots)) }
                    found.append((cuts, results, try await autoframes[0].looks(of: shots)))
                }
                let (before, now) = (found[0], found[1])
                #expect(now.cuts == before.cuts)
                #expect(now.cuts == [10, 40, 70, 100, 110])
                #expect(now.results.map(\.withoutSubject) == before.results.map(\.withoutSubject) && now.results.map { $0.suggestions.map(\.shot) } == before.results.map { $0.suggestions.map(\.shot) })
                // The pictures of people stand still, so only one of the two finds something in them.
                #expect(now.results[0].suggestions.count < now.results[1].suggestions.count)
                for (a, b) in zip(before.results.flatMap(\.suggestions), now.results.flatMap(\.suggestions)) {
                    print("\(a.shot): \(a.crop.cx) \(a.confidence) \(a.doubts), now \(b.crop.cx) \(b.confidence) \(b.doubts)")
                    #expect(abs(a.crop.cx - b.crop.cx) < 0.02 && abs(a.confidence - b.confidence) < 0.1 && a.doubts == b.doubts && (a.movement == nil) == (b.movement == nil))
                }
                // What counts is which Shots look alike. The numbers of one picture move a little with every encoding.
                let pairs = now.looks.indices.flatMap { a in now.looks.indices.map { (a, $0) } }.filter { $0 < $1 }
                let distances = [before, now].map { found in pairs.map { found.looks[$0].distance(to: found.looks[$1]) } }
                print("looks from each other: \(zip(distances[0], distances[1]).map { abs($0 - $1) }.max()!) apart at most")
                #expect(zip(distances[0], distances[1]).allSatisfy { abs($0 - $1) < 0.15 })
            }
        }

        /// The pictures of the Shots and of the sheet for a Cut have the colours they had, also in an upright film.
        @Test(arguments: [hlg, pq]) func thePicturesOfTheShots(_ tags: ColorTags) async throws {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 120)
            (video.width, video.height, video.rotation, video.hdr, video.isNumbered) = (1280, 720, 90, tags, false)
            video.scenes = [Scene(length: 40, look: 1, objects: .none), Scene(length: 70, look: 2, objects: .none), Scene(length: 10, look: 3, objects: .none)]
            try await video.use { url in
                let (source, folder) = (try await Source(url: url), url.deletingLastPathComponent())
                let old = try await source.inRec709(folder.appendingPathComponent("before.mp4"))
                let shots = [20 ..< 40, 40 ..< 110, 110 ..< 120], range = 20 ..< 120
                var pictures: [[CGImage]] = []
                for (name, source) in [("before", old), ("now", source)] {
                    let (proxy, thumbs) = (folder.appendingPathComponent(name), ShotPictures(folder: folder.appendingPathComponent("thumbs-" + name)))
                    _ = try await ProxyPass(source, range: range, folder: proxy).run()
                    try await thumbs.make(for: shots, proxy: proxy, range: range, rate: source.timeline.rate)
                    let film = try await PreviewFilm(source, range: range, proxy: proxy)
                    var own: [CGImage] = []
                    for shot in shots { own.append(try #require(await ShotPictures.load(thumbs.file(for: shot), longSide: 800))) }
                    own.append(try await film.still(at: 115, longSide: 640))
                    pictures.append(own)
                }
                for (a, b) in zip(pictures[0], pictures[1]) {
                    #expect((a.width, a.height) == (b.width, b.height))
                    let (one, other) = (try pixels(a), try pixels(b))
                    let off = zip(one, other).map { abs(Int($0) - Int($1)) }
                    print("\(a.width)x\(a.height): \(Double(off.reduce(0, +)) / Double(off.count)) of 255 apart on average")
                    #expect(Double(off.reduce(0, +)) / Double(off.count) < 1.5)
                }
            }
        }

        private func pixels(_ image: CGImage) throws -> [UInt8] {
            var pixels = [UInt8](repeating: 0, count: 4 * image.width * image.height)
            let context = try #require(CGContext(
                data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 4 * image.width,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return pixels
        }
    }
}
