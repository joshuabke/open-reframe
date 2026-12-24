// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// Why a video cannot be used. For the log and for the app, which has its own words for the user.
public enum SourceError: Error {
    /// There is no video track, or it shows no picture.
    case noPictures
    /// This device cannot decode the video.
    case notDecodable
    /// Neither H.264, HEVC nor ProRes: the file does not say how deep its pictures are, and guessing would cost quality.
    case unknownFormat(codec: String)
    /// The edit list plays a part faster or slower.
    case changedSpeed
    /// The file broke off or the system stopped the decoder. `frame` is the first one that is missing. While a video is
    /// opened this says nothing about the video: it can be tried again.
    case readFailed(frame: Int, underlying: (any Error)?)
}

/// A video, opened: its facts and its Timeline. The file is never changed.
public struct Source: Sendable {
    public let asset: AVURLAsset
    public let trackID: CMPersistentTrackID
    public let facts: SourceFacts
    public let timeline: Timeline
    /// The picture that proved that this device can decode the video.
    private(set) var goodPicture: Int?

    /// - Parameter rate: the rate stored with the Project. Without it the rate is chosen.
    public init(url: URL, rate: FrameRate? = nil) async throws {
        asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw SourceError.noPictures }
        trackID = track.trackID
        facts = try await SourceFacts(asset: asset, track: track)
        guard facts.isDecodable else { throw SourceError.notDecodable }
        timeline = try Timeline(index: try await FrameIndex(track: track), rate: rate)
        // What the system says about the format is a guess. A picture is a proof.
        var first = frames(0 ..< 1).makeAsyncIterator()
        do {
            _ = try await first.next()
            goodPicture = first.picture
        } catch SourceError.readFailed(_, let cause?) where cause.isUnreadableFile {
            throw SourceError.notDecodable
        }
    }

    /// The pictures of the Timeline from `range`, decoded one after the other.
    public func frames(_ range: Range<Int>? = nil, pixelFormat: OSType? = nil) -> FrameSource {
        let all = 0 ..< timeline.length
        return FrameSource(source: self, range: range?.clamped(to: all) ?? all, pixelFormat: pixelFormat ?? facts.pixelFormat)
    }
}
