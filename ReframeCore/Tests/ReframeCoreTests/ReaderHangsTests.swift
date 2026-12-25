// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Synchronization
import Testing
@testable import ReframeCore

/// Lets some fetches hang, counted from 1, until the test is over.
private final class Hanging: Sendable {
    private let state = Mutex((fetches: 0, isOver: false))
    private let hangs: @Sendable (Int) -> Bool

    init(_ hangs: @escaping @Sendable (Int) -> Bool) { self.hangs = hangs }

    var fetches: Int { state.withLock { $0.fetches } }

    func fetch() {
        let number = state.withLock { state in
            state.fetches += 1
            return state.fetches
        }
        while hangs(number), !state.withLock({ $0.isOver }) { usleep(10_000) }
    }

    /// With a limit of a second.
    static func at(_ hangs: @escaping @Sendable (Int) -> Bool, limit: Int = 1, _ body: (Hanging) async throws -> Void) async throws {
        let hanging = Hanging(hangs)
        defer { hanging.state.withLock { $0.isOver = true } }
        try await ReaderHangs.$limit.withValue(limit) { try await body(hanging) }
    }
}

private func seconds(_ body: () async throws -> Void) async rethrows -> Double {
    let start = ContinuousClock.now
    try await body()
    return (ContinuousClock.now - start) / .seconds(1)
}

/// An `AVAssetReader` now and then never comes back (issue 27). Here a fetch that blocks stands in for it.
@Suite(.serialized, .timeLimit(.minutes(2)), .needs(.h264)) struct ReaderHangsTests {
    private var video: TestVideo { .constant((25, 1), timescale: 600, count: 60) }
    private let still = Framing(path: CropPath(still: KeyCrop(cx: 0.5, cy: 0.5, s: 1)))

    /// Every frame shows its own picture all the same.
    @Test(arguments: [1, 2, 30, 60]) func anotherReaderGoesOn(_ hanging: Int) async throws {
        try await video.use { url in
            let source = try await Source(url: url)
            try await Hanging.at({ $0 == hanging }) { hang in
                let numbers = try await FrameSource.$onFetch.withValue(hang.fetch) { try await source.frames().numbers() }
                #expect(numbers == Array(0 ..< 60))
            }
        }
    }

    /// The error says nothing about the video, so it can be tried again.
    @Test func twoAtOnePictureAreAnError() async throws {
        try await video.use { url in
            let source = try await Source(url: url)
            try await Hanging.at({ $0 >= 30 }) { hang in
                await FrameSource.$onFetch.withValue(hang.fetch) {
                    let error = await #expect(throws: SourceError.self) { _ = try await source.frames().numbers() }
                    guard case .readFailed(frame: 29, underlying: is ReaderHangs)? = error else { Issue.record("\(String(describing: error))"); return }
                    #expect(error?.isUnreadableFile == false)
                }
                #expect(hang.fetches == 31)
            }
            try await Hanging.at({ _ in true }) { hang in
                await FrameSource.$onFetch.withValue(hang.fetch) {
                    let error = await #expect(throws: SourceError.self) { _ = try await Source(url: url) }
                    #expect(error?.isUnreadableFile == false)
                }
            }
        }
    }

    /// Each one that hangs keeps its thread and its pictures.
    @Test func threeInOnePassAreAnError() async throws {
        try await video.use { url in
            let source = try await Source(url: url)
            try await Hanging.at({ $0.isMultiple(of: 10) }) { hang in
                await FrameSource.$onFetch.withValue(hang.fetch) {
                    await #expect(throws: SourceError.self) { _ = try await source.frames().numbers() }
                }
                #expect(hang.fetches == 30)
            }
        }
    }

    /// The first picture comes only after all others from the keyframe on.
    @Test func aLongWayFromTheKeyframeIsNoHang() async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 100)
        video.keyframeInterval = 100
        try await video.use { url in
            let source = try await Source(url: url)
            let slow = Mutex(true)
            let hook: @Sendable () -> Void = {
                let isFirst = slow.withLock { slow in
                    defer { slow = false }
                    return slow
                }
                if isFirst { sleep(3) }
            }
            let starts = Mutex(0)
            let numbers = try await ReaderHangs.$limit.withValue(1) {
                try await FrameSource.$onStart.withValue({ starts.withLock { $0 += 1 } }) {
                    try await FrameSource.$onFetch.withValue(hook) { try await source.frames(90 ..< 100).numbers() }
                }
            }
            #expect(numbers == Array(90 ..< 100) && starts.withLock { $0 } == 1)
        }
    }

    /// Whoever closes the Project does not wait for it.
    @Test func cancellingDoesNotWait() async throws {
        try await video.use { url in
            let source = try await Source(url: url)
            let folder = url.deletingLastPathComponent()
            let pass = try ProxyPass(source, folder: folder.appendingPathComponent("proxy"))
            let export = try Export(source, shots: [.init(frames: 0 ..< 60, framing: still)], targetRatio: 9.0 / 16)
            let film = folder.appendingPathComponent("film.mp4")
            for work in [{ _ = try await pass.run() }, { _ = try await export.run(to: film) }] as [@Sendable () async throws -> Void] {
                try await Hanging.at({ $0 >= 20 }, limit: 60) { hang in
                    let task = FrameSource.$onFetch.withValue(hang.fetch) { Task { try await work() } }
                    while hang.fetches < 20 { try await Task.sleep(for: .milliseconds(5)) }
                    let time = await seconds {
                        task.cancel()
                        await #expect(throws: CancellationError.self) { try await task.value }
                    }
                    #expect(time < 20)
                }
            }
            #expect(!FileManager.default.fileExists(atPath: film.path))
            // The folder is free again.
            #expect(try await pass.run().films.count == 1)
        }
    }

    @Test func soundThatHangsEndsTheExport() async throws {
        var video = video
        video.soundStart = 0
        try await video.use { url in
            let source = try await Source(url: url)
            let export = try Export(source, shots: [.init(frames: 0 ..< 60, framing: still)], targetRatio: 9.0 / 16)
            let film = url.deletingLastPathComponent().appendingPathComponent("film.mp4")
            try await Hanging.at({ $0 >= 2 }) { hang in
                await SoundReader.$onFetch.withValue(hang.fetch) {
                    _ = await #expect(throws: ReaderHangs.self) { _ = try await export.run(to: film) }
                }
            }
            try await Hanging.at({ $0 >= 2 }, limit: 60) { hang in
                let task = SoundReader.$onFetch.withValue(hang.fetch) { Task { _ = try await export.run(to: film) } }
                while hang.fetches < 2 { try await Task.sleep(for: .milliseconds(5)) }
                let time = await seconds {
                    task.cancel()
                    await #expect(throws: CancellationError.self) { try await task.value }
                }
                #expect(time < 20)
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) == ["test.mov"])
        }
    }
}
