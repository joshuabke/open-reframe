// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// One frame of the Timeline. The picture is as stored in the file, without rotation and pixel aspect ratio.
/// It must not be written to: with a variable rate two frames may share it.
public struct Frame: @unchecked Sendable {
    public let number: Int
    public let pixelBuffer: CVPixelBuffer
}

/// The only code that turns a Source into frames. Nothing is read ahead beyond what the decoder does itself: the next
/// picture is decoded when it is asked for. It ends when the task is cancelled or the iterator is dropped.
public struct FrameSource: AsyncSequence, Sendable {
    let source: Source
    let range: Range<Int>
    let pixelFormat: OSType

    public func makeAsyncIterator() -> Iterator { Iterator(self) }

    public struct Iterator: AsyncIteratorProtocol {
        private let timeline: Timeline
        private let range: Range<Int>
        private let reader: PictureReader
        private var frame: Int
        /// The decoded picture and its index in the Timeline.
        private var current: (index: Int, picture: PictureReader.Decoded)?

        init(_ frames: FrameSource) {
            (timeline, range, frame) = (frames.source.timeline, frames.range, frames.range.lowerBound)
            reader = PictureReader(
                asset: frames.source.asset, track: frames.source.trackID,
                start: timeline.entry(to: timeline.picture(at: frame)),
                pixelFormat: frames.pixelFormat
            )
        }

        public mutating func next() async throws -> Frame? {
            guard frame < range.upperBound else { return nil }
            try Task.checkCancellation()
            let wanted = timeline.picture(at: frame)
            while (current?.index ?? -1) < wanted {
                let decoded: PictureReader.Decoded?
                do {
                    decoded = try await reader.next()
                } catch let error where !(error is CancellationError) {
                    throw SourceError.readFailed(frame: frame, underlying: error)
                }
                guard let decoded else { throw SourceError.readFailed(frame: frame, underlying: nil) }
                if let index = timeline.picture(shownAt: decoded.time, after: current?.index) { current = (index, decoded) }
            }
            // A picture the decoder left out must not shift the ones after it.
            guard let current, current.index == wanted else { throw SourceError.readFailed(frame: frame, underlying: nil) }
            defer { frame += 1 }
            return Frame(number: frame, pixelBuffer: current.picture.pixelBuffer)
        }
    }
}

extension Timeline {
    /// Where the decoder has to start for this picture: in its middle, so that no rounding leads to the one before.
    func entry(to index: Int) -> CMTime {
        guard index > 0 else { return begin }
        return zero + CMTime(value: pictures[index].start + pictures[index].duration / 2, timescale: timescale)
    }

    /// The picture a decoded buffer belongs to, nil if it belongs to none: the decoder fills gaps in the edit list with
    /// black. The first buffer has the time at which the decoder was started, all others have the start of their
    /// picture, rounded a tick differently at worst.
    func picture(shownAt time: CMTime, after previous: Int?) -> Int? {
        let ticks = (time - zero).ticks(timescale, .nearest)
        guard let previous else {
            let index = pictures.partitioningIndex { $0.start > ticks } - 1
            return index >= 0 && ticks < pictures[index].end ? index : nil
        }
        var (found, distance) = (Int?.none, mediaTick + 1)
        var index = Swift.max(previous + 1, pictures.partitioningIndex { $0.start >= ticks - mediaTick })
        while index < pictures.count, pictures[index].start <= ticks + mediaTick {
            if abs(pictures[index].start - ticks) < distance { (found, distance) = (index, abs(pictures[index].start - ticks)) }
            index += 1
        }
        // A pause may be as short as a tick. It begins where the picture before it ends.
        if let found, pictures[found - 1].end < pictures[found].start, abs(pictures[found - 1].end - ticks) < distance { return nil }
        return found
    }
}

/// Runs an `AVAssetReader` on a queue of its own, because it blocks while it decodes.
actor PictureReader {
    struct Decoded: @unchecked Sendable {
        let time: CMTime
        let pixelBuffer: CVPixelBuffer
    }

    private let queue = DispatchSerialQueue(label: "reframe.decoder", qos: .userInitiated, autoreleaseFrequency: .workItem)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let asset: AVURLAsset
    private let track: CMPersistentTrackID
    private let start: CMTime
    private let pixelFormat: OSType
    private var decoder: Decoder?

    init(asset: AVURLAsset, track: CMPersistentTrackID, start: CMTime, pixelFormat: OSType) {
        self.asset = asset
        self.track = track
        self.start = start
        self.pixelFormat = pixelFormat
    }

    /// The next picture in the order they are shown, nil after the last one.
    func next() async throws -> Decoded? {
        do {
            if decoder == nil {
                guard let track = try await asset.loadTrack(withTrackID: track) else { throw CocoaError(.fileReadCorruptFile) }
                decoder = try Decoder(asset, track, start, pixelFormat)
            }
            guard let decoder else { return nil }
            while true {
                try Task.checkCancellation()
                guard let sample = decoder.output.copyNextSampleBuffer() else {
                    if decoder.reader.status == .failed { throw decoder.reader.error ?? CocoaError(.fileReadUnknown) }
                    return nil
                }
                if let buffer = sample.imageBuffer {
                    return Decoded(time: sample.presentationTimeStamp, pixelBuffer: buffer)
                }
            }
        } catch {
            decoder = nil
            throw error
        }
    }

    private final class Decoder {
        let reader: AVAssetReader
        let output: AVAssetReaderTrackOutput

        init(_ asset: AVAsset, _ track: AVAssetTrack, _ start: CMTime, _ pixelFormat: OSType) throws {
            reader = try AVAssetReader(asset: asset)
            output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ])
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { throw CocoaError(.fileReadCorruptFile) }
            reader.add(output)
            reader.timeRange = CMTimeRange(start: start, end: .positiveInfinity)
            guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        }

        deinit { reader.cancelReading() }
    }
}
