// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Foundation
import Synchronization
import Testing
import VideoToolbox
@testable import ReframeCore

extension ProxyPass.Result {
    /// The numbers in the pictures of all pieces, read the way the app will read them.
    func numbers(_ rate: FrameRate) async throws -> [Int?] {
        var numbers: [Int?] = []
        for film in films {
            let piece = try await Source(url: film, rate: rate)
            #expect(piece.timeline.zero == .zero)
            #expect(film == films.last || piece.timeline.length == 300)
            numbers += try await piece.frames().numbers()
        }
        return numbers
    }

    /// What is stored next to the pieces.
    func states() throws -> [PieceState] {
        try films.map { film in
            var state = try JSONDecoder().decode(PieceState.self, from: Data(contentsOf: film.deletingPathExtension().appendingPathExtension("json")))
            // An encoder need not write the same bytes twice.
            state.filmBytes = 0
            return state
        }
    }
}

extension ProxyPass {
    /// Runs the pass and gives back at which frame it started, too.
    func runNoting() async throws -> (result: Result, start: Int?) {
        let start = Mutex<Int?>(nil)
        let result = try await run { done in start.withLock { $0 = $0 ?? done - 1 } }
        return (result, start.withLock { $0 })
    }
}

struct ProxyFolderTests {
    /// As version 3 wrote it, whose search knew less. Autoframe and the like read the finished films of old Projects, and
    /// nothing makes those again. The search itself does not go on from there.
    @Test func anOlderVersionStillSaysWhatItsFilmsAreFor() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let (brightness, color) = (Data(repeating: 90, count: 64 * 36).base64EncodedString(), Data(repeating: 128, count: 2 * 64 * 36).base64EncodedString())
        let picture = #"{"width":64,"height":36,"brightness":"\#(brightness)","color":"\#(color)"}"#
        let state = #"""
        {"plan":{"version":3,"sourceBytes":5000,"rate":"25","first":100,"end":400,"sensitivity":1},"filmBytes":3,"replacedFrames":0,
        "search":{"sensitivity":1,"reach":2,"flash":7,"next":400,"last":\#(picture),"steps":[{"change":0.5,"likeness":1},{"change":30,"likeness":0.1}],
        "hits":[{"frame":399,"step":{"change":30,"likeness":0.1},"around":{"change":0.5,"likeness":1},"before":\#(picture),"isFlash":false}],"cuts":[250]}}
        """#
        try Data(state.utf8).write(to: folder.appendingPathComponent("0000.json"))
        try Data([1, 2, 3]).write(to: folder.appendingPathComponent("0000.mov"))
        let proxy = ProxyFolder(url: folder)
        let plan = try #require(proxy.plan(0))
        #expect(plan.version == 3 && plan.isHDR == nil && plan.range == 100 ..< 400 && plan.rate == FrameRate(25))
        var now = plan
        now.version = ProxyPlan.version
        #expect(proxy.finished(now).count == 0)
    }

    /// Nothing changes for a Source that is not in HDR: what was stored about its pieces before still counts.
    @Test func onlyHDRIsMentioned() throws {
        var plan = ProxyPlan(sourceBytes: 5000, rate: FrameRate(25), first: 100, end: 400, sensitivity: 1)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(plan), as: UTF8.self) == #"{"end":400,"first":100,"rate":"25","sensitivity":1,"sourceBytes":5000,"version":5}"#)
        plan.isHDR = true
        #expect(String(decoding: try encoder.encode(plan), as: UTF8.self).contains(#""isHDR":true"#))
    }
}

extension FrameSourceTests {
    @Suite(.serialized, .needs(.metal)) struct Pass {
        /// Cancels a pass after so many frames, counted from the start of the Range.
        func breakOff(_ pass: ProxyPass, _ folder: URL, after frames: Int) async throws {
            let task = Task { try await pass.run { if $0 >= frames { withUnsafeCurrentTask { $0?.cancel() } } } }
            await #expect(throws: CancellationError.self) { try await task.value }
            let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            #expect(files.count.isMultiple(of: 2) && !files.contains { $0.contains("draft") }, "\(files)")
        }

        /// Without numbers: their strip has the strongest edges of all and never moves, as if no Cut were one.
        func video(_ lengths: [Int], _ objects: Scene.Objects = .slow) -> TestVideo {
            var video = TestVideo.constant((25, 1), timescale: 600, count: lengths.reduce(0, +))
            video.scenes = lengths.enumerated().map { Scene(length: $0.element, look: $0.offset + 1, objects: objects) }
            video.isNumbered = false
            return video
        }

        /// Cuts on and next to the borders of the pieces: on the second to last, the last and the first frame of one.
        @Test(arguments: [[298, 340, 72], [299, 300, 111], [300, 299, 111], [301, 298, 111], [290, 8, 3, 8, 280, 9, 4, 48]])
        func anInterruptedPassGivesTheSame(_ lengths: [Int]) async throws {
            let video = video(lengths, .fast)
            let cuts = lengths.dropLast().reduce(into: [Int]()) { $0.append(($0.last ?? 0) + $1) }
            try await video.use { url in
                let source = try await Source(url: url)
                let folder = url.deletingLastPathComponent()
                let whole = try await ProxyPass(source, folder: folder.appendingPathComponent("whole")).run()
                #expect(whole.cuts == cuts)
                #expect(whole.replacedFrames == 0)
                #expect(whole.films.count == (video.count + 299) / 300)

                let parts = folder.appendingPathComponent("parts")
                let pass = try ProxyPass(source, folder: parts)
                for frame in [1, 299, 300, 301, 450, 599, 600, 601] { try await breakOff(pass, parts, after: frame) }
                let (result, start) = try await pass.runNoting()
                #expect(start == 600)
                #expect(result.cuts == whole.cuts)
                #expect(try result.states() == whole.states())

                // Everything is there: nothing is decoded again.
                let again = try await pass.runNoting()
                #expect(again.start == nil)
                #expect(again.result == result)
            }
        }

        /// Proxy, search and export read the same frames, also if the decoder leaves out the last picture of a Shot or the
        /// first of the next one.
        @Test func whatTheDecoderLeavesOutMovesNoCut() async throws {
            let missing = [0, 49, 50, 99]
            for isNumbered in [true, false] {
                var video = video([50, 50])
                video.isNumbered = isNumbered
                try await video.use { url in
                    let (source, folder) = (try await Source(url: url), url.deletingLastPathComponent())
                    let pass = try ProxyPass(source, folder: folder.appendingPathComponent("proxy"))
                    let leftOut = LeftOut(missing)
                    let result = try await FrameSource.$isLeftOut.withValue(leftOut.once) { try await pass.run() }
                    #expect(leftOut.isEmpty)
                    #expect(result.replacedFrames == 0)
                    guard isNumbered else {
                        #expect(result.cuts == [50])
                        return
                    }
                    #expect(try await result.numbers(FrameRate(25)) == Array(0 ..< 100))
                    let film = folder.appendingPathComponent("film.mp4")
                    let shot = Export.Shot(frames: 0 ..< 100, framing: Framing(path: CropPath(still: KeyCrop(cx: 0.5, cy: 0.5, s: 1))))
                    let export = try Export(source, shots: [shot], targetRatio: 16.0 / 9, size: .maximum)
                    _ = try await FrameSource.$isLeftOut.withValue(LeftOut(missing).once) { try await export.run(to: film) }
                    #expect(try await Source(url: film).frames().numbers() == Array(0 ..< 100))
                }
            }
        }

        @Test func anInterruptedPassHasTheSameFrames() async throws {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 610)
            video.scenes = [Scene(length: 300, look: 1), Scene(length: 310, look: 2)]
            try await video.use { url in
                let folder = url.deletingLastPathComponent().appendingPathComponent("proxy")
                let pass = try await ProxyPass(Source(url: url), folder: folder)
                for frame in [40, 299, 301, 600] { try await breakOff(pass, folder, after: frame) }
                #expect(try await pass.run().numbers(FrameRate(25)) == Array(0 ..< 610))
            }
        }

        @Test func variableRateAndEditList() async throws {
            var ticks: [Int64] = [0]
            for number in 0 ..< 700 { ticks.append(ticks.last! + [20, 21, 25, 13, 19, 48, 5][number * number % 7]) }
            var video = TestVideo(timescale: 600, ticks: ticks)
            video.shown = ticks[7] + 6 ..< ticks[690]
            try await video.use { url in
                let source = try await Source(url: url)
                let (rate, length) = (source.timeline.rate, source.timeline.length)
                #expect(!source.timeline.isConstant && length > 600)
                let result = try await ProxyPass(source, folder: url.deletingLastPathComponent().appendingPathComponent("proxy")).run()
                #expect(try await result.numbers(rate) == video.expected(rate, length: length))
            }
        }

        @Test(arguments: [(FrameRate(60000, 1001), 600), (FrameRate(120), 90000), (FrameRate(24000, 1001), 24000)] as [(FrameRate, Int32)])
        func otherRates(_ rate: FrameRate, _ timescale: Int32) async throws {
            var video = TestVideo.constant((Int64(rate.numerator), Int64(rate.denominator)), timescale: timescale, count: 320)
            video.scenes = [150, 149, 21].enumerated().map { Scene(length: $0.element, look: $0.offset + 1, objects: .fast) }
            try await video.use { url in
                let result = try await ProxyPass(Source(url: url), folder: url.deletingLastPathComponent().appendingPathComponent("proxy")).run()
                #expect(try await result.numbers(rate) == Array(0 ..< 320))
                // Without the rate from the Project the piece says the same.
                #expect(try await Source(url: result.films[0]).timeline.rate == rate)
            }
            video.isNumbered = false
            try await video.use { url in
                let result = try await ProxyPass(Source(url: url), folder: url.deletingLastPathComponent().appendingPathComponent("proxy")).run()
                #expect(result.cuts == [150, 299])
            }
        }

        @Test func aPartOfTheSource() async throws {
            try await video([120, 200, 200]).use { url in
                let source = try await Source(url: url)
                let folder = url.deletingLastPathComponent().appendingPathComponent("proxy")
                // The Cut at 120 is the start of the Range, not one of its Cuts.
                let pass = try ProxyPass(source, range: 120 ..< 450, folder: folder)
                try await breakOff(pass, folder, after: 310)
                let (result, start) = try await pass.runNoting()
                #expect(start == 300)
                #expect(result.cuts == [320])
                #expect(result.films.count == 2)
                // Another Range starts from the beginning, and nothing of the old one is left.
                let shorter = try await ProxyPass(source, range: 100 ..< 200, folder: folder).runNoting()
                #expect(shorter.start == 0)
                #expect(shorter.result.cuts == [120])
                #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["0000.json", "0000.mov"])
            }
        }

        /// What a crash, an older version or a broken disk may leave behind.
        @Test func onlyWholePiecesOfThisVersionCount() async throws {
            try await video([250, 400, 200]).use { url in
                let source = try await Source(url: url)
                let folder = url.deletingLastPathComponent().appendingPathComponent("proxy")
                let pass = try ProxyPass(source, folder: folder)
                let whole = try await pass.run()
                let (state, film) = (folder.appendingPathComponent("0001.json"), folder.appendingPathComponent("0001.mov"))
                let damages: [(String, Int, () throws -> Void)] = [
                    ("no state", 300, { try FileManager.default.removeItem(at: state) }),
                    ("half a state", 300, { try Data(contentsOf: state).prefix(900).write(to: state) }),
                    ("no film", 300, { try FileManager.default.removeItem(at: film) }),
                    ("half a film", 300, { try Data(contentsOf: film).prefix(5000).write(to: film) }),
                    ("a draft", 600, {
                        try FileManager.default.removeItem(at: folder.appendingPathComponent("0002.json"))
                        try FileManager.default.moveItem(at: folder.appendingPathComponent("0002.mov"), to: folder.appendingPathComponent("0002.draft.mov"))
                    }),
                    ("another version", 0, {
                        let first = folder.appendingPathComponent("0000.json")
                        let text = try String(contentsOf: first, encoding: .utf8)
                        #expect(text.contains("\"version\":\(ProxyPlan.version)"))
                        try text.replacingOccurrences(of: "\"version\":\(ProxyPlan.version)", with: "\"version\":0").write(to: first, atomically: true, encoding: .utf8)
                    }),
                ]
                for (name, from, damage) in damages {
                    try damage()
                    let (result, start) = try await pass.runNoting()
                    #expect(start == from, "\(name)")
                    #expect(result == whole, "\(name)")
                    #expect(try result.states() == whole.states(), "\(name)")
                    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 6, "\(name)")
                }
            }
        }

        @Test func damagedPictures() async throws {
            try await TestVideo.constant((25, 1), timescale: 600, count: 610).use { url in
                let keys = try await keyframes(url)
                let key = try #require(keys.first { $0 > 300 })
                // A group that reaches over the border of two pieces.
                let from = try #require(keys.last(where: { $0 < 300 }))
                try await damage(url, [from])
                let source = try await Source(url: url)
                let folder = url.deletingLastPathComponent()
                let whole = try await ProxyPass(source, folder: folder.appendingPathComponent("whole")).run()
                #expect(whole.replacedFrames == key - from)
                let expected = (0 ..< 610).map { (from ..< key).contains($0) ? from - 1 : $0 }
                #expect(try await whole.numbers(FrameRate(25)) == expected)

                let parts = folder.appendingPathComponent("parts")
                let pass = try ProxyPass(source, folder: parts)
                try await breakOff(pass, parts, after: 301)
                let (result, start) = try await pass.runNoting()
                #expect(start == 300)
                #expect(try result.states() == whole.states())
                #expect(try await result.numbers(FrameRate(25)) == expected)
            }
        }

        @Test func aDamagedEndIsReplaced() async throws {
            let video = TestVideo.constant((25, 1), timescale: 600, count: 310)
            try await video.use { url in
                try await damage(url, 304 ..< 310)
                let source = try await Source(url: url)
                let folder = url.deletingLastPathComponent()
                let whole = try await ProxyPass(source, folder: folder.appendingPathComponent("whole")).run()
                #expect(whole.replacedFrames >= 6)
                let parts = folder.appendingPathComponent("parts")
                let pass = try ProxyPass(source, folder: parts)
                try await breakOff(pass, parts, after: 306)
                let (result, start) = try await pass.runNoting()
                #expect(start == 300)
                #expect(try result.states() == whole.states())
            }
        }

        /// The app starts a pass again while the cancelled one is still stopping, or twice by mistake.
        @Test(arguments: [1, 150, 299, 300, 301, nil]) func twoPassesInOneFolder(_ cancelledAt: Int?) async throws {
            try await video([200, 250, 200]).use { url in
                let source = try await Source(url: url)
                let folder = url.deletingLastPathComponent()
                let whole = try await ProxyPass(source, folder: folder.appendingPathComponent("whole")).run()
                let shared = folder.appendingPathComponent("shared")
                let pass = try ProxyPass(source, folder: shared)

                let (isThere, continuation) = AsyncStream<Void>.makeStream()
                let first = Task { try await pass.run { if $0 == cancelledAt ?? 1 { continuation.finish() } } }
                for await _ in isThere {}
                if cancelledAt != nil { first.cancel() }
                let second = try await pass.run()
                #expect(second.cuts == whole.cuts)
                #expect(try second.states() == whole.states())
                if cancelledAt == nil { #expect(try await first.value == second) } else { _ = await first.result }
                let names = (0 ..< 3).flatMap { ["000\($0).json", "000\($0).mov"] }
                #expect(try FileManager.default.contentsOfDirectory(atPath: shared.path).sorted() == names)
                #expect(try await second.numbers(FrameRate(25)).count == 650)
            }
        }

        @Test func aFullDiskKeepsWhatIsFinished() async throws {
            var video = video([200, 400, 300])
            for index in video.scenes.indices { video.scenes[index].disturbances = [.noise] }
            try await video.use { url in
                let source = try await Source(url: url)
                try await withSmallDisk(megabytes: 12) { disk in
                    let folder = disk.appendingPathComponent("proxy")
                    let pass = try ProxyPass(source, folder: folder)
                    // Room for one piece, but not for all.
                    let filler = disk.appendingPathComponent("filler")
                    let free = try disk.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity!
                    try Data(count: free - 700_000).write(to: filler)
                    await #expect { try await pass.run() } throws: { if case ProxyError.diskFull = $0 { true } else { false } }
                    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                    #expect(files.count.isMultiple(of: 2) && files.count < 6 && !files.contains { $0.contains("draft") })
                    try FileManager.default.removeItem(at: filler)
                    let (result, start) = try await pass.runNoting()
                    #expect(start == files.count / 2 * 300)
                    #expect(result.cuts == [200, 600])
                    #expect(result.films.count == 3)
                }
            }
        }

        @Test func theFilm() async throws {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 60)
            (video.width, video.height, video.rotation, video.soundStart) = (2880, 1920, 90, 0)
            try await video.use { url in
                let result = try await ProxyPass(Source(url: url), folder: url.deletingLastPathComponent().appendingPathComponent("proxy")).run()
                let film = try await Source(url: result.films[0])
                #expect((film.facts.width, film.facts.height, film.facts.rotation, film.facts.isMirrored) == (1920, 1280, 90, false))
                #expect((film.facts.codec, film.facts.bitDepth, film.facts.chroma) == ("avc1", 8, .half))
                #expect(film.facts.colorPrimaries == AVVideoColorPrimaries_ITU_R_709_2)
                #expect(film.facts.transferFunction == AVVideoTransferFunction_ITU_R_709_2)
                #expect(film.facts.yCbCrMatrix == AVVideoYCbCrMatrix_ITU_R_709_2)
                #expect(film.facts.sound == nil)
                let keys = try await keyframes(result.films[0])
                #expect(zip(keys, keys.dropFirst() + [60]).allSatisfy { $1 - $0 <= 13 }, "\(keys)")
            }
        }

        @Test func shapes() async throws {
            var facts = try await TestVideo.constant((25, 1), timescale: 600, count: 2).use { try await Source(url: $0).facts }
            let shape = { (width: Int, height: Int, pixel: (Int, Int)) in
                (facts.width, facts.height, facts.pixelWidth, facts.pixelHeight) = (width, height, pixel.0, pixel.1)
                let shape = ProxyShape(facts)
                return [shape.width, shape.height]
            }
            #expect(shape(3840, 2160, (1, 1)) == [1920, 1080])
            #expect(shape(5952, 3968, (1, 1)) == [1920, 1280])
            #expect(shape(2160, 3840, (1, 1)) == [1080, 1920])
            // Never larger than the Source, always even.
            #expect(shape(1280, 534, (1, 1)) == [1280, 534])
            #expect(shape(641, 359, (1, 1)) == [640, 358])
            // Pixels become square.
            #expect(shape(1440, 1080, (4, 3)) == [1920, 1080])
            #expect(shape(720, 1280, (1, 2)) == [540, 1920])
            for rotation in [0, 90, 180, 270] {
                for isMirrored in [false, true] {
                    (facts.rotation, facts.isMirrored) = (rotation, isMirrored)
                    let turn = ProxyShape(facts).transform
                    #expect((turn.a * turn.d - turn.b * turn.c < 0) == isMirrored)
                    // Where the right edge of the stored picture ends up: right, down, left, up.
                    let right = CGPoint(x: isMirrored ? -1 : 1, y: 0).applying(turn)
                    let angle = CGFloat(rotation) * .pi / 180
                    #expect(abs(right.x - cos(angle)) < 1e-9 && abs(right.y - sin(angle)) < 1e-9)
                }
            }
        }

        /// A picture of one colour as the search for Cuts sees it.
        func inTheProxy(_ y: Int, _ cb: Int = 512, _ cr: Int = 512, primaries: CFString, transfer: CFString, matrix: CFString) async throws -> SmallPicture {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &buffer)
            let picture = try #require(buffer)
            for (key, value) in [(kCVImageBufferColorPrimariesKey, primaries), (kCVImageBufferTransferFunctionKey, transfer), (kCVImageBufferYCbCrMatrixKey, matrix)] {
                CVBufferSetAttachment(picture, key, value, .shouldPropagate)
            }
            CVPixelBufferLockBaseAddress(picture, [])
            for plane in 0 ..< 2 {
                let base = CVPixelBufferGetBaseAddressOfPlane(picture, plane)!, stride = CVPixelBufferGetBytesPerRowOfPlane(picture, plane)
                for row in 0 ..< CVPixelBufferGetHeightOfPlane(picture, plane) {
                    for x in 0 ..< 640 { base.storeBytes(of: UInt16((plane == 0 ? y : x.isMultiple(of: 2) ? cb : cr) << 6), toByteOffset: row * stride + 2 * x, as: UInt16.self) }
                }
            }
            CVPixelBufferUnlockBaseAddress(picture, [])
            return try await withTemporaryFolder { folder in
                var facts = try await TestVideo.constant((25, 1), timescale: 600, count: 2).use { try await Source(url: $0).facts }
                (facts.width, facts.height) = (640, 360)
                (facts.colorPrimaries, facts.transferFunction, facts.yCbCrMatrix) = (primaries as String, transfer as String, matrix as String)
                let writer = try PieceWriter(url: folder.appendingPathComponent("film.mov"), facts: facts, rate: FrameRate(25), first: 0)
                let small = try await writer.append(Frame(number: 0, pixelBuffer: picture, isReplaced: false))
                try await writer.finish()
                return small
            }
        }

        @Test func sdrKeepsItsValues() async throws {
            let (primaries, transfer, matrix) = (kCVImageBufferColorPrimaries_ITU_R_709_2, kCVImageBufferTransferFunction_ITU_R_709_2, kCVImageBufferYCbCrMatrix_ITU_R_709_2)
            for y in [64, 200, 400, 721, 940] {
                let picture = try await inTheProxy(y, primaries: primaries, transfer: transfer, matrix: matrix)
                #expect(picture.brightness.allSatisfy { abs(Int($0) - y / 4) <= 1 } && picture.color.allSatisfy { abs(Int($0) - 128) <= 1 })
            }
        }

        /// All that `SourceFacts.pixelFormat` may ask the decoder for.
        @Test func everyPixelFormat() async throws {
            var facts = try await TestVideo.constant((25, 1), timescale: 600, count: 2).use { try await Source(url: $0).facts }
            (facts.width, facts.height) = (640, 360)
            for chroma in [SourceFacts.Chroma.half, .wide, .full] {
                for depth in [8, 10, 12] {
                    for isFullRange in [false, true] {
                        (facts.chroma, facts.bitDepth, facts.isFullRange) = (chroma, depth, isFullRange)
                        var buffer: CVPixelBuffer?
                        CVPixelBufferCreate(nil, 640, 360, facts.pixelFormat, [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &buffer)
                        let picture = try #require(buffer, "\(chroma) \(depth)")
                        CVPixelBufferLockBaseAddress(picture, [])
                        for plane in 0 ..< 2 {
                            let base = CVPixelBufferGetBaseAddressOfPlane(picture, plane)!
                            let bytes = CVPixelBufferGetBytesPerRowOfPlane(picture, plane) * CVPixelBufferGetHeightOfPlane(picture, plane)
                            // The middle, in the upper bits of 16 if it is more than 8.
                            for offset in 0 ..< bytes { base.storeBytes(of: depth == 8 || offset % 2 == 1 ? 128 : 0, toByteOffset: offset, as: UInt8.self) }
                        }
                        CVPixelBufferUnlockBaseAddress(picture, [])
                        let small = try await withTemporaryFolder { folder in
                            let writer = try PieceWriter(url: folder.appendingPathComponent("film.mov"), facts: facts, rate: FrameRate(25), first: 0)
                            let small = try await writer.append(Frame(number: 0, pixelBuffer: picture, isReplaced: false))
                            try await writer.finish()
                            return small
                        }
                        #expect(small.brightness.allSatisfy { (124 ... 130).contains($0) } && small.color.allSatisfy { (127 ... 129).contains($0) }, "\(chroma) \(depth) \(isFullRange)")
                    }
                }
            }
        }

        /// White on paper is 75 % of the signal in HLG and 58 % in PQ. Both look the same to the search, and as in a film in
        /// Rec.709.
        @Test(.needs(.hevc10), arguments: [(kCVImageBufferTransferFunction_ITU_R_2100_HLG as String, 721), (kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String, 573)])
        func theSearchSeesHDRInRec709(_ transfer: String, _ white: Int) async throws {
            let (primaries, matrix) = (kCVImageBufferColorPrimaries_ITU_R_2020, kCVImageBufferYCbCrMatrix_ITU_R_2020)
            var last = 0
            for y in [64, 200, 350, 500, white] {
                let picture = try await inTheProxy(y, primaries: primaries, transfer: transfer as CFString, matrix: matrix)
                let brightness = Int(picture.brightness[picture.brightness.count / 2])
                #expect(brightness > last && brightness <= 235)
                #expect(picture.color.allSatisfy { abs(Int($0) - 128) <= 1 })
                last = brightness
            }
            #expect(abs(last - 211) <= 1, "\(last)")
            // A red of Rec.2020 needs a larger number in the smaller Rec.709.
            let red = try await inTheProxy(400, 400, 700, primaries: primaries, transfer: transfer as CFString, matrix: matrix)
            #expect(red.color[red.brightness.count + 1] > 180)
        }

        /// The editor shows the Proxy, so its colours are those of the finished film, and they mean the same.
        @Test(.needs(.metal), .needs(.hevc10), arguments: [
            PictureDrawingTests.hlg, PictureDrawingTests.pq, .rec709,
            ColorTags(primaries: AVVideoColorPrimaries_SMPTE_C, transfer: AVVideoTransferFunction_ITU_R_709_2, matrix: AVVideoYCbCrMatrix_ITU_R_601_4),
        ])
        func looksLikeTheExport(_ tags: ColorTags) async throws {
            try await withTemporaryFolder { folder in
                let (original, exported) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("film.mp4"))
                let recipe = TestFilm(pixelFormat: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, tags: tags, video: .constant((25, 1), timescale: 600, count: 5))
                // Eight greys above eight colours.
                try await recipe.write(to: original) { _, picture in
                    picture.paint(0) { x, y in (Double(y < 90 ? 100 + 100 * (x / 40) : 420), 0) }
                    picture.paint(1) { x, y in y < 45 ? (512, 512) : (Double(400 + 32 * (x / 20)), Double(620 - 32 * (x / 20))) }
                }
                let source = try await Source(url: original)
                let proxy = try await Source(url: ProxyPass(source, folder: folder.appendingPathComponent("proxy")).run().films[0])
                let whole = Export.Shot(frames: 0 ..< 5, framing: Framing(path: CropPath(still: KeyCrop(cx: 0.5, cy: 0.5, s: 1))))
                _ = try await Export(source, shots: [whole], targetRatio: 16.0 / 9, size: .maximum, codec: tags.isHDR ? .hevc : .h264).run(to: exported)
                let film = try await Source(url: exported)
                #expect((film.facts.width, film.facts.height, film.facts.bitDepth) == (320, 180, tags.isHDR ? 10 : 8))
                #expect(proxy.facts.colorTags == film.facts.colorTags && proxy.facts.colorTags == tags && proxy.facts.pixelFormat == film.facts.pixelFormat)
                var pictures: [[Int]] = []
                for each in [proxy, film] {
                    for try await frame in each.frames(2 ..< 3) {
                        let planes = (0 ..< 3).map { frame.pixelBuffer.values($0) }
                        pictures.append((0 ..< 16).flatMap { field in
                            let (x, y) = (20 + 40 * (field % 8), 45 + 90 * (field / 8))
                            return [Int(planes[0][x, y]), Int(planes[1][x / 2, y / 2]), Int(planes[2][x / 2, y / 2])]
                        })
                    }
                }
                let off = zip(pictures[0], pictures[1]).map { abs($0 - $1) }.max()!
                print("Proxy and film, \(tags.transfer ?? "no transfer"): \(off) of \(tags.isHDR ? 1023 : 255) apart")
                #expect(off <= (tags.isHDR ? 6 : 2), "\(pictures)")
            }
        }
    }
}
