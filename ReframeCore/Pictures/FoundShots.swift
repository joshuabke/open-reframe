// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// What a pass has found so far, read from its last finished piece. The pass itself says only how far it is.
public struct FoundShots: Equatable, Sendable {
    /// Without a gap from the start of the Range. The last one may still go on.
    public var shots: [Range<Int>]
    /// Frames of the Range that are finished.
    public var done: Int

    init(shots: [Range<Int>], done: Int) { (self.shots, self.done) = (shots, done) }

    /// Nil if no piece is finished yet, or only those of another Range.
    public static func read(proxy: URL, range: Range<Int>) async -> FoundShots? { FoundShots(proxy: proxy, range: range) }

    private init?(proxy: URL, range: Range<Int>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: proxy.path)) ?? []
        guard let last = names.filter({ $0.hasSuffix(".json") }).max(),
              let data = try? Data(contentsOf: proxy.appendingPathComponent(last)),
              let state = try? JSONDecoder().decode(PieceState.self, from: data), state.plan.range == range else { return nil }
        let edges = [range.lowerBound] + state.search.result + [state.next]
        shots = zip(edges, edges.dropFirst()).map { $0 ..< $1 }
        done = state.next - range.lowerBound
    }

    /// Number of finished pieces, once so many frames are done: a reason to look again.
    public static func pieces(after frames: Int) -> Int { max(0, frames - 1) / ProxyFolder.pieceLength }
}
