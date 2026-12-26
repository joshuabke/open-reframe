// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics
import Foundation

/// Reads single frames of a finished Proxy, in Rec.709 with 8 bit also if it is in HDR. Its pieces are videos like any other,
/// so `FrameSource` reads them.
struct ProxyPictures {
    private let folder: ProxyFolder
    private let range: Range<Int>
    private let rate: FrameRate
    private var open: (piece: Int, source: Source, plain: PlainPictures)?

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
            let (source, plain) = try await source(piece)
            let turn = PictureTurn(source.facts)
            var open = wanted
            for try await frame in source.frames(next - first ..< wanted.last! - first + 1) where open.first == first + frame.number {
                let picture = try plain.plain(frame.pixelBuffer)
                try await body(open.removeFirst(), Frame(number: frame.number, pixelBuffer: picture, isReplaced: frame.isReplaced), turn)
            }
            guard open.isEmpty else { throw SuggestionError.proxyIncomplete }
        }
    }

    /// One frame of a Proxy in HDR as it is displayed, for the interface.
    mutating func image(of number: Int, longSide: Int) async throws -> CGImage {
        let (piece, position) = (number - range.lowerBound).quotientAndRemainder(dividingBy: ProxyFolder.pieceLength)
        let (source, _) = try await source(piece)
        for try await frame in source.frames(position ..< position + 1) {
            return try PlainPictures.image(of: frame.pixelBuffer, source.facts, longSide: longSide)
        }
        throw SuggestionError.proxyIncomplete
    }

    private mutating func source(_ piece: Int) async throws -> (Source, PlainPictures) {
        if let open, open.piece == piece { return (open.source, open.plain) }
        // The same frame of another Range is another picture, even if both are equally long.
        guard let plan = folder.plan(piece), plan.range == range, plan.rate == rate else { throw SuggestionError.proxyIncomplete }
        let source = try await Source(url: folder.film(piece), rate: rate)
        let plain = try PlainPictures(source.facts)
        open = (piece, source, plain)
        return (source, plain)
    }
}

public enum SuggestionError: Error {
    /// A piece of the Proxy is missing or belongs to another Range. The pass over the Source has to run first.
    case proxyIncomplete
}
