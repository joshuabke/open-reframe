// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Synchronization

/// Makes a pass wait before its next frame and go on there, without losing the piece it is working on. For when playing
/// and dragging need the decoder more.
public final class PassBrake: Sendable {
    private let state = Mutex(false)

    public init() {}

    public var isOn: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    fileprivate func waitWhileOn() async throws {
        while isOn { try await Task.sleep(for: .milliseconds(20)) }
    }
}

/// The one pass over the Source: it writes the Proxy in pieces and searches for Cuts on the way. If it is cancelled or
/// fails, the same call goes on after the last finished piece.
public struct ProxyPass: Sendable {
    public struct Result: Equatable, Sendable {
        /// The first frame of every new Shot. The start of the Range is not among them.
        public var cuts: [Int]
        /// Frames that repeat the picture before them because their own is damaged.
        public var replacedFrames: Int
        /// The films of the Proxy, 300 frames each but the last.
        public var films: [URL]
    }

    /// Frames of a piece. The last one may have fewer.
    public static let pieceLength = ProxyFolder.pieceLength

    private let source: Source
    private let folder: URL
    private let plan: ProxyPlan

    /// - Parameter range: the whole Source if there is none.
    /// - Parameter folder: is created if it does not exist. What it holds of another pass is deleted.
    /// - Parameter sensitivity: of the search for Cuts. Twice as much finds a Cut that changes the picture half as strongly.
    public init(_ source: Source, range: Range<Int>? = nil, folder: URL, sensitivity: Double = 1) throws {
        let range = source.frames(range).range
        self.source = source
        self.folder = folder
        plan = ProxyPlan(
            sourceBytes: try source.asset.url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0,
            rate: source.timeline.rate, first: range.lowerBound, end: range.upperBound, sensitivity: sensitivity
        )
    }

    /// Two passes in one folder run one after the other, so a new one can be started while a cancelled one still stops.
    /// - Parameter progress: gets the number of frames that are done, after every frame.
    /// - Parameter found: gets what has been found so far, with every piece that is finished. The first time that may be
    ///   the work of an earlier pass.
    public func run(
        brake: PassBrake? = nil, progress: @Sendable (Int) -> Void = { _ in }, found: @Sendable (FoundShots) -> Void = { _ in }
    ) async throws -> Result {
        try await run(PassMethod(), brake: brake, progress: progress, found: found)
    }

    /// For measuring. The app has no choice of methods.
    @_spi(Measuring) public func run(
        _ method: PassMethod, brake: PassBrake? = nil, progress: @Sendable (Int) -> Void = { _ in }, found: @Sendable (FoundShots) -> Void = { _ in }
    ) async throws -> Result {
        let folder = ProxyFolder(url: folder)
        return try await folder.alone { try await run(in: folder, method, brake, progress, found) }
    }

    /// For measuring: how fast the films can be written if nothing has to be waited for.
    /// - Returns: the seconds for a film of `count` frames.
    @_spi(Measuring) public static func writeOnly(_ source: Source, _ count: Int, to url: URL) async throws -> Double {
        let writer = try PieceWriter(url: url, facts: source.facts, rate: source.timeline.rate, first: 0)
        return try await writer.writeAgain(source.frames(0 ..< min(8, source.timeline.length)), count)
    }

    private func run(
        in folder: ProxyFolder, _ method: PassMethod, _ brake: PassBrake?, _ progress: @Sendable (Int) -> Void, _ found: @Sendable (FoundShots) -> Void
    ) async throws -> Result {
        let times = method.times
        let finished = folder.finished(plan)
        var piece = finished.count
        var state = finished.state ?? PieceState(plan: plan, search: CutSearch(first: plan.first, rate: plan.rate, sensitivity: plan.sensitivity))
        try folder.clear(from: piece)
        if piece > 0 { found(FoundShots(state)) }
        var frames = source.frames(state.next ..< plan.end).makeAsyncIterator()
        while state.next < plan.end {
            do {
                var clock = ContinuousClock.now
                let writer = try PieceWriter(url: folder.draft(piece), facts: source.facts, rate: plan.rate, first: state.next, method)
                times?.add(.changing, since: &clock)
                do {
                    let end = min(state.next + ProxyFolder.pieceLength, plan.end)
                    var started = state.next
                    while state.next < end {
                        while started < min(state.next + method.framesInFlight, end) {
                            try await brake?.waitWhileOn()
                            clock = .now
                            guard let frame = try await frames.next() else { throw SourceError.readFailed(frame: started, underlying: nil) }
                            times?.add(.decoding, since: &clock)
                            precondition(frame.number == started)
                            try await writer.start(frame)
                            started += 1
                        }
                        let (frame, small) = try await writer.write()
                        precondition(frame.number == state.next)
                        state.search.add(small)
                        if frame.isReplaced { state.replacedFrames += 1 }
                        progress(state.next - plan.first)
                    }
                    clock = .now
                    try await writer.finish()
                    times?.add(.changing, since: &clock)
                } catch {
                    await writer.cancel()
                    throw error
                }
                try folder.finish(piece, state)
            } catch {
                try? folder.clear(from: piece)
                throw error.isOutOfSpace ? ProxyError.diskFull : error
            }
            piece += 1
            found(FoundShots(state))
        }
        return Result(cuts: state.search.result, replacedFrames: state.replacedFrames, films: (0 ..< piece).map(folder.film))
    }
}

public enum ProxyError: Error {
    /// The finished pieces are kept. With more space the pass goes on after them.
    case diskFull
}
