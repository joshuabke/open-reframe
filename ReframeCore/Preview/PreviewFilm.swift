// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import os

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

/// What the editor plays: all pieces of the Proxy one behind the other, with the sound of the Source.
public struct PreviewFilm: @unchecked Sendable {
    public let range: Range<Int>
    let clock: PreviewClock
    /// Never changed after it was put together.
    let asset: AVComposition
    /// Of the pictures as the decoder hands them out.
    let facts: SourceFacts

    /// - Parameter proxy: the folder of a finished pass over `range`.
    public init(_ source: Source, range: Range<Int>, proxy: URL) async throws {
        let clock = PreviewClock(range: range, rate: source.timeline.rate)
        (self.range, self.clock, facts) = (range, clock, source.facts.ofProxy)
        let (films, composition) = (ProxyFolder(url: proxy), AVMutableComposition())
        guard let pictures = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw CocoaError(.featureUnsupported)
        }
        for (index, first) in stride(from: range.lowerBound, to: range.upperBound, by: ProxyFolder.pieceLength).enumerated() {
            let piece = AVURLAsset(url: films.film(index), options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            guard let track = try await piece.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
            let (start, end) = (clock.time(of: first), clock.time(of: min(first + ProxyFolder.pieceLength, range.upperBound)))
            try pictures.insertTimeRange(CMTimeRange(start: .zero, duration: end - start), of: track, at: start)
            if index == 0 { pictures.preferredTransform = try await track.load(.preferredTransform) }
            try Task.checkCancellation()
        }
        // The rules of the export. Sound that cannot be read must not keep anybody from the pictures.
        let times = CMTimeRange(start: source.timeline.time(of: range.lowerBound), end: source.timeline.time(of: range.upperBound))
        do { try await SoundPlan(source.asset, times)?.insert(into: composition) } catch is CancellationError { throw CancellationError() } catch {
            Self.logger.error("no sound: \(error.logText, privacy: .public)")
        }
        guard let copy = composition.copy() as? AVComposition else { throw CocoaError(.featureUnsupported) }
        asset = copy
    }

    private static let logger = Logger(subsystem: "ReframeCore", category: "Preview")

    /// One picture as it is displayed, without a Crop.
    /// - Parameter longSide: in pixels.
    public func still(at frame: Int, longSide: Int) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: longSide, height: longSide)
        (generator.requestedTimeToleranceBefore, generator.requestedTimeToleranceAfter) = (.zero, .zero)
        return try await generator.image(at: clock.middle(of: frame)).image
    }
}
