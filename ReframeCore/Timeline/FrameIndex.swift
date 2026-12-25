// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// Start and duration of a picture in ticks.
struct PictureSpan: Equatable, Sendable {
    var start: Int64
    var duration: Int64

    var end: Int64 { start + duration }
}

/// All pictures of a video track in the order they are shown, in the times of the media, and the edit list that says
/// which part of them is shown when.
struct FrameIndex: Sendable {
    let timescale: Int32
    let pictures: [PictureSpan]
    let segments: [CMTimeMapping]
    /// Starts of the pictures that can be decoded without the ones before them, ascending.
    let keyframes: [Int64]

    init(timescale: Int32, pictures: [PictureSpan], segments: [CMTimeMapping], keyframes: [Int64] = []) {
        self.timescale = timescale
        self.pictures = pictures
        self.segments = segments
        self.keyframes = keyframes
    }

    /// Reads the sample table without decoding anything.
    init(track: AVAssetTrack) async throws {
        let (scale, trackSegments) = try await track.load(.naturalTimeScale, .segments)
        guard let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder() else { throw SourceError.noPictures }
        var pictures: [PictureSpan] = []
        var keyframes: [Int64] = []
        repeat {
            let (start, duration) = (cursor.presentationTimeStamp, cursor.currentSampleDuration)
            guard start.isNumeric else { continue }
            pictures.append(PictureSpan(start: start.ticks(scale, .nearest), duration: duration.isNumeric ? duration.ticks(scale, .nearest) : 0))
            let sync = cursor.currentSampleSyncInfo
            if sync.sampleIsFullSync.boolValue || sync.sampleIsPartialSync.boolValue { keyframes.append(pictures.last!.start) }
            if pictures.count.isMultiple(of: 1024) { try Task.checkCancellation() }
        } while cursor.stepInDecodeOrder(byCount: 1) == 1

        self.init(
            timescale: scale,
            pictures: Self.inShownOrder(pictures),
            segments: trackSegments.filter { !$0.isEmpty }.map(\.timeMapping),
            keyframes: keyframes.sorted()
        )
    }

    /// How many pictures the decoder goes through before it reaches the one that starts at `start`: those from the
    /// keyframe on.
    func picturesFromKeyframe(to start: Int64) -> Int {
        let key = keyframes.partitioningIndex { $0 > start } - 1
        let first = key >= 0 ? pictures.partitioningIndex { $0.start >= keyframes[key] } : 0
        return pictures.partitioningIndex { $0.start >= start } - first
    }

    /// The time base in which all times of media and edit list are whole numbers. If there is none that a `CMTime` can
    /// hold, it is the one of the media.
    var commonTimescale: Int32 {
        var common = Int64(timescale)
        for segment in segments {
            for range in [segment.source, segment.target] {
                for other in [range.start.timescale, range.duration.timescale].map(Int64.init) where other > 0 {
                    var (a, b) = (common, other)
                    while b > 0 { (a, b) = (b, a % b) }
                    common = common / a * other
                    guard common <= Int32.max else { return timescale }
                }
            }
        }
        return Int32(common)
    }

    /// Files store durations in decoding order, where they say nothing about how long a picture is shown. That is the
    /// distance to the next one. All durations together are the length of the media, which gives the last one.
    static func inShownOrder(_ decoded: [PictureSpan]) -> [PictureSpan] {
        guard !decoded.isEmpty else { return [] }
        let total = decoded.reduce(0) { $0 + $1.duration }
        var pictures = decoded.sorted { $0.start < $1.start }
        for index in pictures.indices.dropLast() {
            pictures[index].duration = pictures[index + 1].start - pictures[index].start
        }
        let last = pictures.count - 1
        let rest = total - (pictures[last].start - pictures[0].start)
        if rest > 0 { pictures[last].duration = rest }
        return pictures
    }
}
