// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// Reads single frames of a finished Proxy. Its pieces are videos like any other, so `FrameSource` reads them.
struct ProxyPictures {
    private let folder: ProxyFolder
    private let range: Range<Int>
    private let rate: FrameRate
    private var open: (piece: Int, source: Source)?

    init(proxy: URL, range: Range<Int>, rate: FrameRate) {
        (folder, self.range, self.rate) = (ProxyFolder(url: proxy), range, rate)
    }

    /// Hands over these frames of the Timeline one after the other. The frame itself counts within its piece.
    /// - Parameter frames: ascending.
    mutating func visit(_ frames: [Int], _ body: (_ number: Int, Frame, PictureTurn) async throws -> Void) async throws {
        var rest = frames[...]
        while let next = rest.first {
            let piece = (next - range.lowerBound) / ProxyFolder.pieceLength
            let first = range.lowerBound + piece * ProxyFolder.pieceLength
            let wanted = rest.prefix { $0 < first + ProxyFolder.pieceLength }
            rest = rest.dropFirst(wanted.count)
            let source = try await source(piece)
            let turn = PictureTurn(source.facts)
            var open = wanted
            for try await frame in source.frames(next - first ..< wanted.last! - first + 1) where open.first == first + frame.number {
                try await body(open.removeFirst(), frame, turn)
            }
            guard open.isEmpty else { throw SuggestionError.proxyIncomplete }
        }
    }

    private mutating func source(_ piece: Int) async throws -> Source {
        if let open, open.piece == piece { return open.source }
        // The same frame of another Range is another picture, even if both are equally long.
        guard let plan = folder.plan(piece), plan.range == range, plan.rate == rate else { throw SuggestionError.proxyIncomplete }
        let source = try await Source(url: folder.film(piece), rate: rate)
        open = (piece, source)
        return source
    }
}

public enum SuggestionError: Error {
    /// A piece of the Proxy is missing or belongs to another Range. The pass over the Source has to run first.
    case proxyIncomplete
}
