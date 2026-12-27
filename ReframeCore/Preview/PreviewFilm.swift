// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import os

let previewLogger = Logger(subsystem: "ReframeCore", category: "Preview")

/// When a frame of the Range is played. The first one is at zero.
struct PreviewClock: Equatable, Sendable {
    let range: Range<Int>
    let rate: FrameRate

    func time(of frame: Int) -> CMTime { CMTime(value: Int64(frame - range.lowerBound) * Int64(rate.denominator), timescale: rate.numerator) }

    /// Far from both neighbours, so no rounding leads to one of them.
    func middle(of frame: Int) -> CMTime {
        CMTime(value: (2 * Int64(frame - range.lowerBound) + 1) * Int64(rate.denominator), timescale: 2 * rate.numerator)
    }

    /// The frame a picture shows. Its time may be rounded to a tick of some time base, so a quarter of a frame before
    /// its start still counts.
    func frame(at time: CMTime) -> Int {
        let (ticks, frame) = (4 * Int128(time.value) * Int128(rate.numerator), 4 * Int128(time.timescale) * Int128(rate.denominator))
        let number = range.lowerBound + Int(floorDivide(ticks + frame / 4, frame))
        return min(max(number, range.lowerBound), range.upperBound - 1)
    }
}

/// What the editor plays: the finished pieces of the Proxy one behind the other, with the sound of the Source.
public struct PreviewFilm: @unchecked Sendable {
    /// The frames it has: the Range, or its beginning as long as the pass is running.
    public let range: Range<Int>
    /// Nothing more comes behind it.
    public var isWhole: Bool { range == whole }
    private let whole: Range<Int>
    private let source: Source
    private let proxy: URL
    let clock: PreviewClock
    /// Never changed after it was put together.
    let asset: AVComposition
    /// Of the pictures as the decoder hands them out.
    let facts: SourceFacts

    /// - Parameter range: of the pass.
    /// - Parameter done: frames that are finished, see `FoundShots`. All of them if there is none.
    /// - Parameter proxy: the folder of the pass.
    public init(_ source: Source, range: Range<Int>, done: Int? = nil, proxy: URL) async throws {
        try await self.init(source, range, done ?? range.count, proxy, after: nil)
    }

    /// The same film with the pieces that were finished since.
    public func grown(to done: Int) async throws -> PreviewFilm {
        done > range.count ? try await PreviewFilm(source, whole, done, proxy, after: self) : self
    }

    private init(_ source: Source, _ whole: Range<Int>, _ done: Int, _ proxy: URL, after last: PreviewFilm?) async throws {
        // Only whole pieces count.
        let done = done < whole.count ? done / ProxyFolder.pieceLength * ProxyFolder.pieceLength : whole.count
        guard done > 0 else { throw CocoaError(.fileReadNoSuchFile) }
        let range = whole.lowerBound ..< whole.lowerBound + done
        let (clock, films) = (PreviewClock(range: range, rate: source.timeline.rate), ProxyFolder(url: proxy))
        (self.range, self.whole, self.source, self.proxy, self.clock, facts) = (range, whole, source, proxy, clock, source.facts.ofProxy(isHDR: films.plan(0)?.isHDR == true))
        guard let composition = last == nil ? AVMutableComposition() : last?.asset.mutableCopy() as? AVMutableComposition,
              let pictures = composition.tracks(withMediaType: .video).first
                  ?? composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw CocoaError(.featureUnsupported)
        }
        for first in stride(from: last?.range.upperBound ?? range.lowerBound, to: range.upperBound, by: ProxyFolder.pieceLength) {
            let index = (first - range.lowerBound) / ProxyFolder.pieceLength
            let piece = AVURLAsset(url: films.film(index), options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            guard let track = try await piece.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
            let (start, end) = (clock.time(of: first), clock.time(of: min(first + ProxyFolder.pieceLength, range.upperBound)))
            try pictures.insertTimeRange(CMTimeRange(start: .zero, duration: end - start), of: track, at: start)
            if index == 0 { pictures.preferredTransform = try await track.load(.preferredTransform) }
            try Task.checkCancellation()
        }
        // Put in anew as a whole, so it has no seam where a piece begins.
        composition.tracks(withMediaType: .audio).forEach(composition.removeTrack)
        // The rules of the export. Sound that cannot be read must not keep anybody from the pictures.
        let times = CMTimeRange(start: source.timeline.time(of: range.lowerBound), end: source.timeline.time(of: range.upperBound))
        do { try await SoundPlan(source.asset, times)?.insert(into: composition) } catch is CancellationError { throw CancellationError() } catch {
            previewLogger.error("no sound: \(error.logText, privacy: .public)")
        }
        guard let copy = composition.copy() as? AVComposition else { throw CocoaError(.featureUnsupported) }
        asset = copy
    }

    /// One picture as it is displayed, without a Crop. In Rec.709, also from a film in HDR.
    /// - Parameter longSide: in pixels.
    public func still(at frame: Int, longSide: Int) async throws -> CGImage {
        if facts.isHDR {
            var pictures = ProxyPictures(proxy: proxy, range: whole, rate: clock.rate)
            return try await pictures.image(of: frame, longSide: longSide)
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: longSide, height: longSide)
        (generator.requestedTimeToleranceBefore, generator.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await generator.image(at: clock.middle(of: frame)).image
    }
}
