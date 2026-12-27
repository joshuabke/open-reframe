// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics
import CoreVideo
import Foundation
import Synchronization
import ImageIO
import Testing
@testable import ReframeCore

// MARK: What moves

/// A picture as the decoder hands it out, painted with brightness only.
private func picture(_ brightness: (_ x: Double, _ y: Double) -> Double) -> CVPixelBuffer {
    let (width, height) = (640, 360)
    var made: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &made)
    CVPixelBufferLockBaseAddress(made!, [])
    let (base, stride) = (CVPixelBufferGetBaseAddressOfPlane(made!, 0)!.assumingMemoryBound(to: UInt8.self), CVPixelBufferGetBytesPerRowOfPlane(made!, 0))
    for y in 0 ..< height {
        for x in 0 ..< width { base[y * stride + x] = UInt8(min(max(brightness(Double(x) / Double(width), Double(y) / Double(height)), 0), 1) * 219 + 16) }
    }
    CVPixelBufferUnlockBaseAddress(made!, [])
    return made!
}

/// A picture from the mockups, larger than what is seen of it at first, so that a camera can move over it.
private let scenery: @Sendable (_ x: Double, _ y: Double) -> Double = {
    let (width, height) = (960, 540)
    var pixels = [UInt8](repeating: 0, count: width * height)
    let source = CGImageSourceCreateWithURL(Scene.Still.file("k09") as CFURL, nil)!
    CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        .draw(CGImageSourceCreateImageAtIndex(source, 0, nil)!, in: CGRect(x: 0, y: 0, width: width, height: height))
    let values = pixels.map { 0.1 + Double($0) / 255 * 0.7 }
    return { x, y in
        let (x, y) = ((0.2 + 0.6 * x) * Double(width), (0.2 + 0.6 * y) * Double(height))
        let (column, row) = (min(max(Int(x), 0), width - 2), min(max(Int(y), 0), height - 2))
        let (dx, dy) = (x - Double(column), y - Double(row))
        let above = values[row * width + column] * (1 - dx) + values[row * width + column + 1] * dx
        let below = values[(row + 1) * width + column] * (1 - dx) + values[(row + 1) * width + column + 1] * dx
        return above * (1 - dy) + below * dy
    }
}()

private func disc(_ x: Double, _ y: Double, at centre: Double, radius: Double = 0.07) -> Bool {
    hypot(x - centre, (y - 0.5) * 9 / 16) < radius
}

private let upright = try! PictureTurn(JSONDecoder().decode(SourceFacts.self, from: JSONEncoder().encode(Project.sample().source)))

private func change(_ before: CVPixelBuffer, _ now: CVPixelBuffer) throws -> PictureChange {
    try CameraMovement(before: GrayPicture(before, turn: upright), now: GrayPicture(now, turn: upright)).change()
}

/// Vision blocks while it works, so it gets a thread of its own here as well. A machine with few cores would stand still.
@globalActor actor VisionThread {
    static let shared = VisionThread()
    private let queue = DispatchSerialQueue(label: "reframe.tests.vision")
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
}

@Suite(.needs(.vision)) @VisionThread struct CameraMovementTests {
    @Test(arguments: [(0.0, 0.0), (0.03, 0.0), (-0.08, 0.02), (0.15, -0.05)]) func theCameraAlone(_ way: (x: Double, y: Double)) throws {
        let result = try change(picture(scenery), picture { scenery($0 + way.x, $1 + way.y) })
        #expect(result.moved.isEmpty && !result.isLost)
        #expect(abs(result.shift.x - way.x) < 0.01 && abs(result.shift.y - way.y * 9 / 16) < 0.01, "\("\(result.shift)")")
        #expect(abs(result.travel - hypot(way.x, way.y * 9 / 16)) < 0.01)
    }

    @Test func zooming() throws {
        let result = try change(picture(scenery), picture { scenery(0.5 + ($0 - 0.5) / 1.05, 0.5 + ($1 - 0.5) / 1.05) })
        #expect(result.moved.isEmpty && !result.isLost && abs(result.shift.x) < 0.01 && abs(result.travel - 0.022) < 0.004)
    }

    @Test(arguments: [0.0, 0.05]) func somethingInFrontOfIt(_ shift: Double) throws {
        let result = try change(picture { disc($0, $1, at: 0.2) ? 0.95 : scenery($0, $1) }, picture { disc($0, $1, at: 0.27) ? 0.95 : scenery($0 + shift, $1) })
        #expect(!result.isLost && !result.moved.isEmpty && abs(result.shift.x - shift) < 0.01)
        for area in result.moved { #expect(area.strength > 4 && result.span(of: area, .x).lowerBound > 0.05 - shift && result.span(of: area, .x).upperBound < 0.42) }
    }

    @Test func lightAndNoiseDoNotCount() throws {
        var random = SeededNumbers(state: 5)
        let still = picture(scenery)
        let others: [(String, CVPixelBuffer)] = [
            ("brighter", picture { 1.2 * scenery($0, $1) }),
            ("darker", picture { 0.5 * scenery($0, $1) }),
            ("a lamp on one side", picture { scenery($0, $1) * (0.6 + 0.6 * $0) }),
            ("noise", picture { scenery($0, $1) + Double.random(in: -0.12 ... 0.12, using: &random) }),
        ]
        for (name, other) in others {
            for result in [try change(still, other), try change(other, still)] {
                #expect(result.moved.isEmpty && !result.isLost && result.travel < 0.01, "\(name)")
            }
        }
    }

    @Test func nothingToSee() throws {
        for picture in [picture { _, _ in 0 }, picture { _, y in 0.5 + 0.3 * y }] {
            let result = try change(picture, picture)
            #expect(result.moved.isEmpty && !result.isLost && result.travel < 0.01)
        }
    }

    @Test func anotherPictureIsNoMovement() throws {
        #expect(try change(picture(scenery), picture { scenery($1 + 3, 5 - $0) }).isLost)
    }
}

/// A picture whose pixels are not in memory is an error, not the end of the app.
@Test func aPictureWithoutMemoryIsAnError() throws {
    var (planes, sides, strides) = ([UnsafeMutableRawPointer?](repeating: nil, count: 2), [64, 32], [64, 64])
    var (heights, made) = (sides, CVPixelBuffer?.none)
    CVPixelBufferCreateWithPlanarBytes(
        nil, 64, 64, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, 0, 2, &planes, &sides, &heights, &strides, nil, nil, nil, &made
    )
    let picture = try #require(made)
    #expect(throws: CocoaError.self) { try GrayPicture.lock(picture, .readOnly) }
    #expect(throws: CocoaError.self) { try GrayPicture(picture, turn: upright) }
    #expect(throws: CocoaError.self) { try SmallPicture(picture) }
}

/// The same way as the transform with which the Proxy is stored.
@Test(arguments: [0, 90, 180, 270], [false, true]) func turningMatchesTheProxy(_ rotation: Int, _ isMirrored: Bool) {
    var facts = Project.sample().source
    (facts.width, facts.height, facts.rotation, facts.isMirrored) = (64, 48, rotation, isMirrored)
    let transform = ProxyShape(facts).transform
    let whole = CGRect(x: 0, y: 0, width: 64, height: 48).applying(transform)
    for (x, y) in [(0, 0), (5, 0), (0, 7), (31, 20)] {
        let stored = PictureTurn(facts).stored(x, y, width: 64, height: 48)
        let shown = CGPoint(x: Double(stored.x) + 0.5, y: Double(stored.y) + 0.5).applying(transform)
        #expect(abs(shown.x - whole.minX - Double(x) - 0.5) < 1e-6 && abs(shown.y - whole.minY - Double(y) - 0.5) < 1e-6)
    }
}

// MARK: The whole way

extension TestVideo {
    /// Shots with pictures from the mockups, or with generated scenery where there is no name.
    static func stills(_ scenes: [Scene], width: Int = 640, height: Int = 360, rotation: Int = 0) -> TestVideo {
        var video = TestVideo.constant((25, 1), timescale: 600, count: scenes.reduce(0) { $0 + $1.length })
        (video.width, video.height, video.rotation, video.scenes, video.isNumbered) = (width, height, rotation, scenes, false)
        return video
    }

    /// With the Proxy and its Cuts.
    func suggest<Result>(_ target: TargetRatio = .portrait, _ attention: Attention = .movement, _ body: (Autoframe, ShotList) async throws -> Result) async throws -> Result {
        try await use { url in
            let source = try await Source(url: url)
            let folder = url.deletingLastPathComponent().appendingPathComponent("proxy")
            let result = try await ProxyPass(source, folder: folder).run()
            let formula = CropFormula(sourceRatio: source.facts.aspectRatio, targetRatio: target.value, rate: source.timeline.rate)
            let autoframe = Autoframe(proxy: folder, range: 0 ..< source.timeline.length, formula: formula, sourceRatio: source.facts.aspectRatio, attention: attention)
            return try await body(autoframe, ShotList(range: 0 ..< source.timeline.length, cuts: result.cuts))
        }
    }
}

@Suite(.needs(.vision), .serialized) struct AutoframeTests {
    @Test func pictures() {
        let rate = FrameRate(24)
        #expect(Autoframe.samples(of: 7 ..< 8, rate) == [7])
        #expect(Autoframe.samples(of: 7 ..< 9, rate) == [7, 8])
        #expect(Autoframe.samples(of: 10 ..< 20, rate) == [10, 14, 19])
        let long = Autoframe.samples(of: 100 ..< 1000, rate)
        #expect(long.first == 100 && long.last == 999 && long.count == 114)
        #expect(zip(long, long.dropFirst()).allSatisfy { (7 ... 8).contains($1 - $0) })
        #expect(Autoframe.samples(of: 0 ..< 1200, FrameRate(120)).count == 31)
        // A twenty-fifth of a second before.
        #expect(Autoframe.near([10, 14, 19], rate) == [13, 18] && Autoframe.near([7, 8], rate).isEmpty && Autoframe.near([7], rate).isEmpty)
        #expect(Autoframe.near([0, 40, 80], FrameRate(120)) == [35, 75])
    }

    /// Eyes and mouth are around 0.55 in both pictures. The faces are as wide as the Crop. The Shots reach over the border
    /// of two pieces.
    @Test(arguments: [0, 90, 180, 270]) func facesInAnyDirection(_ rotation: Int) async throws {
        let scenes = [Scene(length: 280, still: .init(name: "schnitt-a")), Scene(length: 60, still: .init(name: "schnitt-b"))]
        let (width, height) = rotation % 180 == 0 ? (640, 360) : (360, 640)
        try await TestVideo.stills(scenes, width: width, height: height, rotation: rotation).suggest(.portrait, .people) { autoframe, _ in
            let found = try await autoframe.run([250 ..< 280, 280 ..< 340, 339 ..< 340]).suggestions
            try #require(found.count == 3)
            #expect((0.48 ... 0.62).contains(found[0].crop.cx) && (0.48 ... 0.62).contains(found[1].crop.cx) && (0.48 ... 0.62).contains(found[2].crop.cx))
            #expect(found.allSatisfy { $0.confidence > 0.8 && $0.movement == nil && $0.crop.cy == 0.5 && $0.crop.s == 1 })
        }
    }

    /// Stored narrower than shown, with pixels that are wider than high.
    @Test func pixelsThatAreNotSquare() async throws {
        var video = TestVideo.stills([Scene(length: 30, still: .init(name: "schnitt-a"))], width: 480)
        video.pixelAspect = (4, 3)
        try await video.suggest(.portrait, .people) { autoframe, _ in
            let found = try await autoframe.run([0 ..< 30]).suggestions
            #expect(abs(autoframe.sourceRatio - 16.0 / 9) < 0.01 && (0.48 ... 0.62).contains(found[0].crop.cx) && found[0].confidence > 0.8)
        }
    }

    /// Now the Crop can only go up and down.
    @Test func aTargetWiderThanTheSource() async throws {
        try await TestVideo.stills([Scene(length: 30, still: .init(name: "k09"))], width: 480).suggest(TargetRatio(16, 9)!, .people) { autoframe, _ in
            let found = try await autoframe.run([0 ..< 30]).suggestions
            #expect(found[0].crop.cx == 0.5 && found[0].crop.cy < 0.42 && found[0].confidence > 0.8)
        }
    }

    /// Somebody large who stands still at the right, and two small things that move at the left.
    @Test func whatMovesComesBeforeAPerson() async throws {
        let scenes = [Scene(length: 50, objects: .hands, still: .init(name: "k11")), Scene(length: 50, still: .init(name: "k05"))]
        try await TestVideo.stills(scenes).suggest { autoframe, _ in
            let found = try await autoframe.run([0 ..< 50, 50 ..< 100])
            // A person who does not move is nothing to it, not even if there is nothing else.
            #expect(found.withoutSubject == [50 ..< 100])
            let hands = try #require(found.suggestions.first)
            #expect((0.17 ... 0.27).contains(hands.crop.cx) && hands.confidence > Suggestion.unsureBelow, "\(hands)")
            #expect(try await autoframe.movement(in: 50 ..< 100) == nil)

            let people = Autoframe(proxy: autoframe.proxy, range: autoframe.range, formula: autoframe.formula, sourceRatio: autoframe.sourceRatio, attention: .people)
            let faces = try await people.run([0 ..< 50, 50 ..< 100]).suggestions
            #expect(faces.count == 2 && faces.allSatisfy { (0.45 ... 0.7).contains($0.crop.cx) }, "\(faces)")

            // One of them in another way than the rest, in one run.
            let done = Mutex<[Int]>([])
            let both = try await autoframe.run([0 ..< 50, 50 ..< 100], own: [50 ..< 100: .people]) { number in done.withLock { $0.append(number) } }
            #expect(both.suggestions == [hands, faces[1]] && both.attention == .movement && both.own == [50 ..< 100: .people] && done.withLock { $0 } == [1, 2])
        }
    }

    @Test func somethingThatMoves() async throws {
        try await TestVideo.stills([Scene(length: 60, look: 5, objects: .left), Scene(length: 60, look: 5, objects: .left, disturbances: [.flicker])]).suggest { autoframe, _ in
            let found = try await autoframe.run([0 ..< 60, 60 ..< 120]).suggestions
            try #require(found.count == 2)
            #expect((0.1 ... 0.3).contains(found[0].crop.cx) && (0.1 ... 0.3).contains(found[1].crop.cx))
            #expect(found.allSatisfy { $0.confidence > Suggestion.unsureBelow && $0.movement == nil })
        }
    }

    /// A disc goes from one side to the other in eight seconds, or from the top to the bottom.
    @Test(arguments: [0, 90]) func theMovementHitsWhatMoves(_ rotation: Int) async throws {
        let scenes = [Scene(length: 200, look: 5, objects: .across), Scene(length: 60, look: 5, objects: .left), Scene(length: 60, look: 3, objects: .none)]
        try await TestVideo.stills(scenes, rotation: rotation).suggest(rotation == 0 ? .portrait : TargetRatio(16, 9)!) { autoframe, _ in
            let path = try #require(try await autoframe.movement(in: 0 ..< 200))
            for frame in 0 ..< 200 {
                let crop = autoframe.formula.crop(path, zoom: 1, at: frame, of: 200), disc = Scene.Objects.across(frame, of: 200)
                let (centre, size) = rotation == 0 ? (crop.cx, crop.w) : (crop.cy, crop.h)
                #expect(abs(disc - centre) + 0.06 < size / 2, "frame \(frame): \(disc) and \(centre)")
            }
            // It goes round in one place, and here is nothing at all.
            #expect(try await autoframe.movement(in: 200 ..< 260) == nil)
            #expect(try await autoframe.movement(in: 260 ..< 320) == nil)
        }
    }

    @Test func twoPeopleAreUnsure() async throws {
        try await TestVideo.stills([Scene(length: 30, still: .init(name: "k01"))]).suggest(.portrait, .people) { autoframe, _ in
            let found = try await autoframe.run([0 ..< 30]).suggestions
            #expect(found[0].confidence < 0.6 && found[0].doubts.contains(.onlyOneFits))
        }
    }

    @Test func nothingButTheCamera() async throws {
        // A slow pan, a still picture and black, and then something that moves.
        let scenes = [Scene(length: 50, look: 5, objects: .none, pan: 0.004), Scene(length: 50, look: 3, objects: .none), Scene(length: 50, look: 3, objects: .none, disturbances: [.blackout(at: 0, lasting: 50)]), Scene(length: 50, look: 5, objects: .left)]
        try await TestVideo.stills(scenes).suggest { autoframe, _ in
            // The user has framed the second one himself and asks for it.
            let start = ShotList(range: 0 ..< 200, cuts: [50, 100, 150]).zoomed(1, to: 2)
            let done = Mutex<[Int]>([])
            let found = try await autoframe.run(start.map(\.frames)) { number in done.withLock { $0.append(number) } }
            #expect(found.withoutSubject == [0 ..< 50, 50 ..< 100, 100 ..< 150] && found.suggestions.map(\.shot) == [150 ..< 200])
            #expect(done.withLock { $0 } == [1, 2, 3, 4])
            // They stay as they are, without a "?".
            let result = start.withSuggestions(found, since: start)
            #expect(Array(result.prefix(3)) == Array(start.prefix(3)) && result[3].mode == .autoframe && !result.contains(where: \.isUnsure))
            let asked = try await autoframe.run([50 ..< 100])
            #expect(asked == AutoframeResult(withoutSubject: [50 ..< 100]))
            #expect(start.withSuggestions(asked, since: start, asked: [50 ..< 100]) == start)
        }
    }

    @Test func theSameCameraAgain() async throws {
        // Every camera pans a little, and never the same way twice.
        let names = ["schnitt-a", "k09", "schnitt-a", "k16", "k09", "schnitt-b", "schnitt-a"]
        let scenes = names.enumerated().map { Scene(length: 20, still: .init(name: $0.element), pan: 0.001 * Double($0.offset + 1)) }
        try await TestVideo.stills(scenes).suggest { autoframe, _ in
            let shots = ShotList(range: 0 ..< 140, cuts: Array(stride(from: 20, to: 140, by: 20)))
            let looks = LookDistances(try await autoframe.looks(of: shots.map(\.frames)))
            let edited = shots.zoomed(2, to: 2)
            for index in shots.indices {
                let expected = shots.indices.filter { $0 != index && names[$0] == names[index] }
                let similar = edited.similar(to: index, looks)
                #expect(similar.map { $0.shot.lowerBound / 20 }.sorted() == expected)
                #expect(similar.allSatisfy { $0.isSelected == ($0.shot != 40 ..< 60) })
                #expect(similar.map(\.distance) == similar.map(\.distance).sorted())
            }
            // After an edit the look of the old Shot no longer counts.
            #expect(edited.split(at: 45).similar(to: 0, looks).map(\.shot.lowerBound) == [120])
        }
    }

    @Test func cancelledAndIncomplete() async throws {
        try await TestVideo.stills([Scene(length: 100, look: 1), Scene(length: 100, look: 2), Scene(length: 100, look: 3), Scene(length: 100, look: 4)], width: 320, height: 180).suggest { autoframe, _ in
            let shots = [0 ..< 20, 100 ..< 120, 200 ..< 220, 290 ..< 310]
            let done = Mutex<[Int]>([])
            let task = Task { try await autoframe.run(shots) { number in
                done.withLock { $0.append(number) }
                if number == 2 { withUnsafeCurrentTask { $0?.cancel() } }
            } }
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(done.withLock { $0 } == [1, 2])
            // Cancelled after the last Shot is cancelled as well.
            let late = Task { try await autoframe.run([0 ..< 1]) { _ in withUnsafeCurrentTask { $0?.cancel() } } }
            await #expect(throws: CancellationError.self) { try await late.value }
            let whole = try await autoframe.run(shots)
            #expect((whole.suggestions.map(\.shot) + whole.withoutSubject).sorted { $0.lowerBound < $1.lowerBound } == shots)

            // The Proxy of another Range, shorter or just as long.
            for range in [0 ..< 700, 100 ..< 500] {
                let other = Autoframe(proxy: autoframe.proxy, range: range, formula: autoframe.formula, sourceRatio: autoframe.sourceRatio)
                await #expect(throws: SuggestionError.self) { try await other.run([range.lowerBound ..< range.lowerBound + 10]) }
            }
            // One that is still being made: the film of a piece is there before its state.
            try FileManager.default.removeItem(at: autoframe.proxy.appendingPathComponent("0001.json"))
            let third = try await autoframe.run([200 ..< 220])
            #expect(third.suggestions == whole.suggestions.filter { $0.shot == shots[2] } && third.withoutSubject == whole.withoutSubject.filter { $0 == shots[2] })
            await #expect(throws: SuggestionError.self) { try await autoframe.run([310 ..< 330]) }
        }
    }

    /// Looks to the right in one picture and to the left in the other.
    @Test(arguments: [0, 90]) func whereAFaceLooks(_ rotation: Int) async throws {
        let scenes = [Scene(length: 10, still: .init(name: "schnitt-a")), Scene(length: 10, still: .init(name: "schnitt-b"))]
        let (width, height) = rotation == 0 ? (640, 360) : (360, 640)
        try await TestVideo.stills(scenes, width: width, height: height, rotation: rotation).suggest { autoframe, _ in
            var pictures = ProxyPictures(proxy: autoframe.proxy, range: autoframe.range, rate: autoframe.formula.rate)
            let study = PictureStudy()
            var gazes: [Double] = []
            try await pictures.visit([5, 15]) { _, frame, turn in
                gazes += try await study.sight(frame, number: 0, turn: turn, .people).faces.map(\.gaze)
            }
            #expect(gazes.count == 2 && gazes[0] > 0.15 && gazes[1] < -0.15, "\(gazes)")
        }
    }
}
