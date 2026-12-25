// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Synchronization
import Testing
@testable import ReframeCore

/// Fetches that take longer than others, and a clock that knows only them. How busy the machine is does not matter: the
/// seconds pass only while such a fetch blocks, and only for whoever waits for it.
private final class Hanging: Sendable {
    private struct State {
        var fetches = 0
        /// The fetch that blocks and for which nobody has counted the seconds yet.
        var blocked: (number: Int, seconds: Int)?
        /// The last one that had enough time.
        var done = 0
        var ranOut = 0
        var isOver = false
    }

    private let state = Mutex(State())
    private let seconds: @Sendable (Int) -> Int?

    private init(_ seconds: @escaping @Sendable (Int) -> Int?) { self.seconds = seconds }

    var fetches: Int { state.withLock { $0.fetches } }
    /// How often somebody gave up waiting.
    var ranOut: Int { state.withLock { $0.ranOut } }

    func fetch() {
        let blocked = state.withLock { state in
            state.fetches += 1
            state.blocked = seconds(state.fetches).map { (state.fetches, $0) }
            return state.blocked
        }
        guard let blocked else { return }
        while !state.withLock({ $0.isOver || $0.done == blocked.number }) { usleep(1000) }
    }

    /// Returns when the limit is over, which it never is for a fetch that takes no longer.
    private func wait(_ limit: Int) async throws {
        while true {
            let isOver = state.withLock { state in
                // Who waited for an earlier fetch was cancelled before this one began.
                guard !Task.isCancelled, let blocked = state.blocked else { return false }
                state.blocked = nil
                if blocked.seconds > limit { state.ranOut += 1 } else { state.done = blocked.number }
                return blocked.seconds > limit
            }
            if isOver { return }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// The fetches, counted from 1, take so many seconds. Without a clock no limit is ever over.
    static func taking(_ seconds: @escaping @Sendable (Int) -> Int?, hasClock: Bool = true, _ body: (Hanging) async throws -> Void) async throws {
        let hanging = Hanging(seconds)
        defer { hanging.state.withLock { $0.isOver = true } }
        let wait: @Sendable (Int) async throws -> Void = { limit in
            if hasClock { try await hanging.wait(limit) } else { try await Task.sleep(for: .seconds(100_000)) }
        }
        try await ReaderHangs.$wait.withValue(wait) { try await body(hanging) }
    }

    /// These never come back before the test is over.
    static func at(_ hangs: @escaping @Sendable (Int) -> Bool, hasClock: Bool = true, _ body: (Hanging) async throws -> Void) async throws {
        try await taking({ hangs($0) ? .max : nil }, hasClock: hasClock, body)
    }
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
                #expect(numbers == Array(0 ..< 60) && hang.ranOut == 1)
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
                #expect(hang.ranOut == 2)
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
                #expect(hang.ranOut == 3)
            }
        }
    }

    /// The first picture comes only after all others from the keyframe on, also if a part of the edit list begins there.
    /// The keyframes of this file are 0 and 75. A busy encoder puts them where it likes.
    @Test(arguments: [false, true]) func aLongWayFromTheKeyframeIsNoHang(_ isCut: Bool) async throws {
        var url = try #require(Bundle.module.url(forResource: "long-b-groups", withExtension: "mov"))
        try await withTemporaryFolder { folder in
            if isCut {
                let part = { (from: Int64, to: Int64) in CMTimeRange(start: CMTime(value: from, timescale: 25), end: CMTime(value: to, timescale: 25)) }
                let target = folder.appendingPathComponent("cut.mov")
                try await splice(url, [part(0, 70), part(70, 150)], to: target)
                url = target
            }
            let source = try await Source(url: url)
            #expect(source.timeline.parts.count == (isCut ? 2 : 1))
            // Longer than any other picture may take.
            try await Hanging.taking({ $0 == 1 ? ReaderHangs.limit + 5 : nil }) { hang in
                let numbers = try await FrameSource.$onFetch.withValue(hang.fetch) { try await source.frames(70 ..< 80).numbers() }
                #expect(numbers == Array(70 ..< 80) && hang.ranOut == 0)
            }
        }
    }

    /// The only one with the real clock. However slow the machine is, this call does not come back before.
    @Test func theSecondsPass() async {
        let isOver = Mutex(false)
        await #expect(throws: ReaderHangs.self) {
            try await DispatchQueue(label: "hangs").call(limit: 1) { while !isOver.withLock({ $0 }) { usleep(1000) } }
        }
        isOver.withLock { $0 = true }
    }

    /// Whoever closes the Project does not wait for it: the fetch blocks for as long as the test runs.
    @Test func cancellingDoesNotWait() async throws {
        try await video.use { url in
            let source = try await Source(url: url)
            let folder = url.deletingLastPathComponent()
            let pass = try ProxyPass(source, folder: folder.appendingPathComponent("proxy"))
            let export = try Export(source, shots: [.init(frames: 0 ..< 60, framing: still)], targetRatio: 9.0 / 16)
            let film = folder.appendingPathComponent("film.mp4")
            for work in [{ _ = try await pass.run() }, { _ = try await export.run(to: film) }] as [@Sendable () async throws -> Void] {
                try await Hanging.at({ $0 >= 20 }, hasClock: false) { hang in
                    let task = FrameSource.$onFetch.withValue(hang.fetch) { Task { try await work() } }
                    while hang.fetches < 20 { try await Task.sleep(for: .milliseconds(5)) }
                    task.cancel()
                    await #expect(throws: CancellationError.self) { try await task.value }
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
            try await Hanging.at({ $0 >= 2 }, hasClock: false) { hang in
                let task = SoundReader.$onFetch.withValue(hang.fetch) { Task { _ = try await export.run(to: film) } }
                while hang.fetches < 2 { try await Task.sleep(for: .milliseconds(5)) }
                task.cancel()
                await #expect(throws: CancellationError.self) { try await task.value }
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path) == ["test.mov"])
        }
    }
}
