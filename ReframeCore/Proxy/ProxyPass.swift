// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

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
    public func run(progress: @Sendable (Int) -> Void = { _ in }) async throws -> Result {
        let folder = ProxyFolder(url: folder)
        return try await folder.alone { try await run(in: folder, progress: progress) }
    }

    private func run(in folder: ProxyFolder, progress: @Sendable (Int) -> Void) async throws -> Result {
        let finished = folder.finished(plan)
        var piece = finished.count
        var state = finished.state ?? PieceState(plan: plan, search: CutSearch(first: plan.first, rate: plan.rate, sensitivity: plan.sensitivity))
        try folder.clear(from: piece)
        let shape = ProxyShape(source.facts)
        var frames = source.frames(state.next ..< plan.end).makeAsyncIterator()
        while state.next < plan.end {
            do {
                let writer = try PieceWriter(url: folder.draft(piece), shape: shape, rate: plan.rate, first: state.next)
                do {
                    for _ in state.next ..< min(state.next + ProxyFolder.pieceLength, plan.end) {
                        guard let frame = try await frames.next() else { throw SourceError.readFailed(frame: state.next, underlying: nil) }
                        precondition(frame.number == state.next)
                        state.search.add(try await writer.append(frame))
                        if frame.isReplaced { state.replacedFrames += 1 }
                        progress(state.next - plan.first)
                    }
                    try await writer.finish()
                } catch {
                    await writer.cancel()
                    throw error
                }
                try folder.finish(piece, state)
            } catch {
                try? folder.clear(from: piece)
                throw error.isDiskFull ? ProxyError.diskFull : error
            }
            piece += 1
        }
        return Result(cuts: state.search.result, replacedFrames: state.replacedFrames, films: (0 ..< piece).map(folder.film))
    }
}

public enum ProxyError: Error {
    /// The finished pieces are kept. With more space the pass goes on after them.
    case diskFull
}

extension Error {
    /// AVFoundation wraps the error of the file system.
    fileprivate var isDiskFull: Bool {
        let error = self as NSError
        switch (error.domain, error.code) {
        case (AVFoundationErrorDomain, AVError.diskFull.rawValue), (NSCocoaErrorDomain, CocoaError.fileWriteOutOfSpace.rawValue),
             (NSPOSIXErrorDomain, Int(ENOSPC)), (NSOSStatusErrorDomain, -34): return true
        default: return error.underlyingErrors.contains { $0.isDiskFull }
        }
    }
}
