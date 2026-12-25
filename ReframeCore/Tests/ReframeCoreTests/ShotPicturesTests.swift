// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics
import Foundation
import ImageIO
@testable import ReframeCore
import Synchronization
import Testing

extension FrameSourceTests {
    @Suite(.serialized) struct Pictures {
        /// Colour of the middle of a stored picture, 0 to 255.
        private func colour(_ file: URL) async throws -> [Int] {
            let image = try #require(await ShotPictures.load(file, longSide: 800))
            var pixel = [UInt8](repeating: 0, count: 4)
            let context = try #require(CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return pixel.prefix(3).map(Int.init)
        }

        private func difference(_ a: [Int], _ b: [Int]) -> Int { zip(a, b).map { abs($0 - $1) }.max() ?? 0 }

        /// A Range that does not start at zero, over the border of two pieces: every Shot gets a picture of its own
        /// scene, also one of a single frame.
        @Test func everyShotGetsItsMiddleFrame() async throws {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 420)
            video.scenes = [Scene(length: 100, look: 1, objects: .none), Scene(length: 250, look: 2, objects: .none), Scene(length: 70, look: 3, objects: .none)]
            video.isNumbered = false
            try await video.use { url in
                let folder = url.deletingLastPathComponent()
                let source = try await Source(url: url)
                let proxy = folder.appendingPathComponent("proxy")
                let range = 50 ..< 420
                let found = Mutex<FoundShots?>(nil)
                let result = try await ProxyPass(source, range: range, folder: proxy).run(found: { news in found.withLock { $0 = news } })
                #expect(result.cuts == [100, 350])
                #expect(found.withLock { $0 } == FoundShots(range: range, cuts: [100, 350], settled: 420, done: 370))

                let pictures = ShotPictures(folder: folder.appendingPathComponent("thumbs"))
                let shots = [50 ..< 100, 100 ..< 350, 350 ..< 420, 99 ..< 100, 100 ..< 101, 349 ..< 350, 350 ..< 351]
                try await pictures.make(for: shots, proxy: proxy, range: range, rate: source.timeline.rate)
                var colours: [[Int]] = []
                for shot in shots { colours.append(try await colour(pictures.file(for: shot))) }
                let scenes = Array(colours.prefix(3))
                #expect(min(difference(scenes[0], scenes[1]), difference(scenes[1], scenes[2]), difference(scenes[0], scenes[2])) > 12)
                for (index, scene) in zip(3..., [0, 1, 1, 2]) { #expect(difference(colours[index], scenes[scene]) < 6, "\(shots[index])") }
            }
        }

        /// The pictures for picking a part of a short video. Its next keyframe may be as far away as the whole of it.
        @Test func picturesNoFartherOffThanAsked() async throws {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 40)
            video.scenes = [Scene(length: 20, look: 1, objects: .none), Scene(length: 20, look: 2, objects: .none)]
            video.isNumbered = false
            try await video.use { url in
                let source = try await Source(url: url)
                var found: [Int: [Int]] = [:]
                for await picture in source.pictures(at: [10, 30], within: 5, longSide: 80) {
                    let file = url.deletingLastPathComponent().appending(path: "\(picture.frame).png")
                    let target = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
                    CGImageDestinationAddImage(target, picture.image, nil)
                    #expect(CGImageDestinationFinalize(target))
                    found[picture.frame] = try await colour(file)
                }
                let (one, other) = (try #require(found[10]), try #require(found[30]))
                #expect(difference(one, other) > 12, "\(found)")
            }
        }

        /// What is not finished gets no picture, and a deleted Project does not come back.
        @Test func onlyWhatIsThere() async throws {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 320)
            video.isNumbered = false
            try await video.use { url in
                let folder = url.deletingLastPathComponent()
                let source = try await Source(url: url)
                let proxy = folder.appendingPathComponent("proxy")
                _ = try await ProxyPass(source, folder: proxy).run()
                let films = try FileManager.default.contentsOfDirectory(at: proxy, includingPropertiesForKeys: nil)
                for file in films where file.lastPathComponent.hasPrefix("0001") { try FileManager.default.removeItem(at: file) }

                let pictures = ShotPictures(folder: folder.appendingPathComponent("thumbs"))
                try await pictures.make(for: [0 ..< 100, 304 ..< 320], proxy: proxy, range: 0 ..< 320, rate: source.timeline.rate)
                #expect(await ShotPictures.load(pictures.file(for: 0 ..< 100), longSide: 100) != nil)
                #expect(await ShotPictures.load(pictures.file(for: 304 ..< 320), longSide: 100) == nil)
                try await pictures.makeCover(of: source)
                #expect(await ShotPictures.load(pictures.cover, longSide: 100)?.width == 100)

                let gone = folder.appendingPathComponent("deleted")
                await #expect(throws: (any Error).self) {
                    try await ShotPictures(folder: gone.appendingPathComponent("thumbs")).makeCover(of: source)
                }
                #expect(!FileManager.default.fileExists(atPath: gone.path))
            }
        }
    }
}
