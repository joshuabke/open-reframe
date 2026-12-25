// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// What a pass has found up to the end of a finished piece.
public struct FoundShots: Equatable, Sendable {
    /// Of the whole pass.
    public let range: Range<Int>
    /// The first frame of every new Shot, as far as that is certain.
    public let cuts: [Int]
    /// No Cut before this frame can still be found. The last frames of a piece need those that follow, and black needs
    /// its end.
    let settled: Int
    /// Frames of the Range that are finished.
    public let done: Int

    init(range: Range<Int>, cuts: [Int], settled: Int, done: Int) {
        (self.range, self.cuts, self.settled, self.done) = (range, cuts, settled, done)
    }

    init(_ state: PieceState) {
        let isWhole = state.next == state.plan.end
        range = state.plan.range
        cuts = isWhole ? state.search.result : state.search.settledCuts
        settled = isWhole ? state.next : state.search.settled
        done = state.next - state.plan.first
    }

    /// Without a gap from the start of the Range. The last one may still go on.
    public var shots: [Range<Int>] {
        let edges = [range.lowerBound] + cuts + [range.lowerBound + done]
        return zip(edges, edges.dropFirst()).map { $0 ..< $1 }
    }

    /// Reads the last finished piece. Nil if there is none yet, or only those of another Range.
    public static func read(proxy: URL, range: Range<Int>) async -> FoundShots? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: proxy.path)) ?? []
        guard let last = names.filter({ $0.hasSuffix(".json") }).max(),
              let data = try? Data(contentsOf: proxy.appendingPathComponent(last)),
              let state = try? JSONDecoder().decode(PieceState.self, from: data), state.plan.range == range else { return nil }
        return FoundShots(state)
    }

    /// Number of finished pieces, once so many frames are done: a reason to look again.
    public static func pieces(after frames: Int) -> Int { max(0, frames - 1) / ProxyFolder.pieceLength }
}
