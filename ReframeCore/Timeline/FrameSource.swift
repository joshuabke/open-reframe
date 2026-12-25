// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import os

private let logger = Logger(subsystem: "ReframeCore", category: "FrameSource")

/// One frame of the Timeline. The picture is as stored in the file, without rotation and pixel aspect ratio.
/// It must not be written to: with a variable rate two frames may share it.
public struct Frame: @unchecked Sendable {
    public let number: Int
    public let pixelBuffer: CVPixelBuffer
    /// The picture of this frame is damaged. This is the one before it, or the first good one if there is none before.
    public let isReplaced: Bool
}

/// The only code that turns a Source into frames. Nothing is read ahead beyond what the decoder does itself: the next
/// picture is decoded when it is asked for. It ends when the task is cancelled or the iterator is dropped.
///
/// A damaged picture does not end it: the one before stays until the next good one, or up to the end if no more than a
/// second is missing there. It fails if more is missing, or for a reason that has nothing to do with the pictures.
///
/// It never waits for a decoder that hangs: a new one gets the same picture.
public struct FrameSource: AsyncSequence, Sendable {
    let source: Source
    let range: Range<Int>
    let pixelFormat: OSType

    /// Called whenever a decoder starts, which fails if this does. For tests.
    @TaskLocal static var onStart: (@Sendable () throws -> Void)?
    /// Called before a picture is fetched from the decoder, which fails if this does. For tests.
    @TaskLocal static var onFetch: (@Sendable () throws -> Void)?
    /// Whether the decoder leaves out the picture it has just decoded, by the time it has. For tests.
    @TaskLocal static var isLeftOut: (@Sendable (CMTime) -> Bool)?

    public func makeAsyncIterator() -> Iterator { Iterator(self) }

    public struct Iterator: AsyncIteratorProtocol {
        /// A decoded picture and its index in the Timeline.
        private typealias Picture = (index: Int, buffer: CVPixelBuffer)
        /// A picture behind a gap, and the one after it if that was needed as a proof.
        private typealias Good = (picture: Picture, next: Picture?)

        /// So many pictures behind a gap are tried one by one. The decoder gives up at a damaged picture even if no other
        /// needs it, so up to the next keyframe only what is stored before it can come. H.264 and HEVC let at most 16
        /// pictures be shown before one that is stored ahead of them.
        private static let near = 16
        /// After so many failures in a row it is time to ask whether it is the decoder that does not work.
        private static let doubt = 64
        /// So many decoders may hang in one pass. Each of them keeps its memory for as long as the app runs.
        private static let mostHangs = 3

        private let frames: FrameSource
        private var frame: Int
        private var shown: Picture?
        /// Already decoded, but later than the frame. Two at most.
        private var ahead: [Picture] = []
        /// Runs on from picture to picture. Nil if it has to be started behind the last one.
        private var reader: PictureReader?
        /// It has not given a picture yet.
        private var isFresh = true
        /// The last picture that came from the decoder.
        private var last = -1
        /// Nothing good comes any more, up to the end.
        private var isOver = false
        /// Decoder starts in a row that gave nothing.
        private var failures = 0
        /// Pictures at which a decoder hung.
        private var hangs: [Int] = []

        init(_ frames: FrameSource) {
            (self.frames, frame) = (frames, frames.range.lowerBound)
        }

        private var timeline: Timeline { frames.source.timeline }
        /// Index of the picture that was shown last.
        var picture: Int? { shown?.index }

        public mutating func next() async throws -> Frame? {
            guard frame < frames.range.upperBound else { return nil }
            let wanted = timeline.picture(at: frame)
            do {
                try Task.checkCancellation()
                if shown == nil { try await start(at: wanted) }
                while let shown, shown.index < wanted, !isOver {
                    guard let next = try await decode() else {
                        isOver = true
                        break
                    }
                    guard next.index <= wanted else {
                        ahead.insert(next, at: 0)
                        break
                    }
                    self.shown = next
                }
            } catch let error where !(error is CancellationError) {
                throw SourceError.readFailed(frame: frame, underlying: error)
            }
            guard let shown else { throw SourceError.readFailed(frame: frame, underlying: nil) }
            defer { frame += 1 }
            return Frame(number: frame, pixelBuffer: shown.buffer, isReplaced: shown.index != wanted)
        }

        /// Finds the first picture. If the wanted one is damaged, this is a good one before it, and from there it goes on
        /// as if the frames before had been read. So every frame shows the same, wherever the decoder starts.
        private mutating func start(at wanted: Int) async throws {
            last = wanted - 1
            if let picture = try await pull(), picture.index == wanted {
                if stands(alone: wanted) {
                    shown = picture
                } else if let next = try await pull(), next.index == wanted + 1 {
                    (shown, ahead) = (picture, [next])
                }
            }
            guard shown == nil else { return }
            var found = try await firstGood(of: wanted ..< wanted + 1)
            var end = wanted + 1
            for entry in timeline.entries.prefix(while: { $0 <= wanted }).reversed() where found == nil {
                found = try await firstGood(of: entry ..< Swift.min(entry + Self.near, end))
                end = entry
            }
            // Without a good one before it, the first good one at all.
            if let found { shown = take(found) } else { shown = try await open(after: -1) }
        }

        /// The next picture that can be decoded. Nil if there is none up to the end.
        private mutating func decode() async throws -> Picture? {
            if !ahead.isEmpty { return ahead.removeFirst() }
            let previous = last
            if let picture = try await pull(), picture.index == previous + 1 { return picture }
            (reader, last) = (nil, previous)
            return try await open(after: previous)
        }

        /// What the running decoder hands out next. Nil at the end and if it gives up, which says little: it reads ahead,
        /// and good pictures that nobody has fetched by then are gone. Sometimes it leaves out damaged pictures at the
        /// end and calls that a success. On a busy device it now and then leaves out a good one and goes on.
        private mutating func pull() async throws -> Picture? {
            do {
                repeat {
                    if reader == nil {
                        guard last + 1 < timeline.pictures.count else { return nil }
                        (reader, isFresh) = (try reader(at: last + 1), true)
                    }
                    while let decoded = try await reader?.next() {
                        guard let index = timeline.picture(shownAt: decoded.time, after: isFresh ? nil : last), index > last else { continue }
                        (last, isFresh, failures) = (index, false, 0)
                        return (index, decoded.pixelBuffer)
                    }
                    // At the end of a part of the edit list the next decoder takes over.
                    reader = nil
                } while !isFresh && timeline.parts.contains { $0.first == last + 1 }
            } catch where error.isDamage {
            } catch is ReaderHangs { try abandon(at: last + 1) }
            return nil
        }

        /// The decoder that hangs is left behind, and the picture counts as missing. If a second one hangs there too, the
        /// reason will not go away while the pass waits.
        private mutating func abandon(at index: Int) throws {
            (reader, hangs) = (nil, hangs + [index])
            let count = hangs.count
            logger.error("a decoder hangs at picture \(index), \(count) in this pass")
            if hangs.count == Self.mostHangs || hangs.dropLast().contains(index) { throw ReaderHangs() }
        }

        /// The next good picture behind one after which the running decoder did not go on. Every picture is asked for
        /// alone, so nothing behind it can take it away.
        ///
        /// A picture counts as damaged only if it fails twice and the decoder works in between. Otherwise a moment in
        /// which the decoder fails, as on a busy phone, would replace good pictures. In long damage only the nearest get
        /// the second attempt, so it does not take twice as long.
        private mutating func open(after previous: Int) async throws -> Picture? {
            let end = timeline.pictures.count
            var found = try await search(previous + 1 ..< end)
            while found?.picture.index != previous + 1 {
                try await checkDecoder()
                guard let earlier = try await search(previous + 1 ..< (found?.picture.index ?? end), keyframes: Self.doubt) else { break }
                found = earlier
            }
            if let found, found.picture.index == previous + 1 { return take(found) }
            // For whoever wonders why a picture stands still. The frames say it too.
            logger.error("cannot be decoded: pictures \(previous + 1) to \((found?.picture.index ?? end) - 1)")
            if let found { return take(found) }
            guard previous >= 0, timeline.pictures[end - 1].end - timeline.pictures[previous].end <= Int64(timeline.timescale) else {
                throw SourceError.noPictures
            }
            return nil
        }

        /// The pictures get their turn one by one, and after the nearest ones only the keyframes.
        private mutating func search(_ range: Range<Int>, keyframes: Int = .max) async throws -> Good? {
            guard let next = range.first else { return nil }
            // It follows a good one, so it needs no proof.
            if let picture = try await alone(next) { return (picture, nil) }
            let near = next + 1 ..< Swift.max(next + 1, Swift.min(next + Self.near, range.upperBound))
            let entries = timeline.entries[timeline.entries.partitioningIndex { $0 >= near.upperBound }...].prefix { $0 < range.upperBound }.prefix(keyframes)
            return try await firstGood(of: [Array(near), Array(entries)].joined())
        }

        /// The first of these pictures that can be decoded and is not there by chance.
        ///
        /// Among pictures that depend on a damaged one the decoder now and then hands out one that it had finished before
        /// it noticed. Whether it does is chance, so a picture behind a gap counts only if the next one comes too.
        private mutating func firstGood(of pictures: some Sequence<Int>) async throws -> Good? {
            for index in pictures {
                guard let picture = try await alone(index) else { continue }
                if stands(alone: index) { return (picture, nil) }
                if let next = try await alone(index + 1) { return (picture, next) }
            }
            return nil
        }

        /// Needs no picture before it, or has none behind it that could prove it.
        private func stands(alone index: Int) -> Bool {
            let entry = timeline.entries.partitioningIndex { $0 >= index }
            return index == timeline.pictures.count - 1 || entry < timeline.entries.count && timeline.entries[entry] == index
        }

        /// The running decoder has to start again behind these.
        private mutating func take(_ good: Good) -> Picture {
            (reader, ahead) = (nil, good.next.map { [$0] } ?? [])
            last = good.next?.index ?? good.picture.index
            return good.picture
        }

        /// Decodes one picture and nothing behind it. Nil if it does not come because of damage.
        private mutating func alone(_ index: Int) async throws -> Picture? {
            do {
                let reader = try reader(at: index, isAlone: true)
                while let decoded = try await reader.next() {
                    guard let found = timeline.picture(shownAt: decoded.time, after: nil), found >= index else { continue }
                    guard found == index else { break }
                    failures = 0
                    return (index, decoded.pixelBuffer)
                }
            } catch where error.isDamage {
            } catch is ReaderHangs {
                try abandon(at: index)
                return try await alone(index)
            }
            failures += 1
            if failures.isMultiple(of: Self.doubt) { try await checkDecoder() }
            return nil
        }

        /// Fails if the decoder does not even give the picture that it gave when the Source was opened. Long damage in
        /// the file looks the same otherwise. While the Source is being opened there is no such picture, so then a
        /// number of failures has to do.
        private func checkDecoder() async throws {
            guard let good = frames.source.goodPicture else {
                if failures >= 1000 { throw SourceError.noPictures }
                return
            }
            guard try await reader(at: good, isAlone: true).next() != nil else { throw SourceError.noPictures }
        }

        private func reader(at index: Int, isAlone: Bool = false) throws -> PictureReader {
            try FrameSource.onStart?()
            let start = timeline.entry(to: index)
            // Alone as short as possible: the reader stops behind the picture that is shown then. Otherwise up to the end of
            // the part of the edit list: a reader that goes on into the next one now and then hangs.
            let end = isAlone ? start + CMTime(value: 1, timescale: timeline.timescale) : timeline.endOfPart(with: index)
            return PictureReader(
                asset: frames.source.asset, track: frames.source.trackID, range: CMTimeRange(start: start, end: end),
                pixelFormat: frames.pixelFormat, limit: ReaderHangs.limit(after: timeline.picturesFromKeyframe(to: index))
            )
        }
    }
}

extension Error {
    /// The decoder could not make sense of a picture. If the system takes the decoder away, that is something else:
    /// skipping pictures then would lose good ones.
    fileprivate var isDamage: Bool {
        let error = self as NSError
        return error.domain == AVFoundationErrorDomain && error.code == AVError.decodeFailed.rawValue && !isInterruption
    }
}

extension Timeline {
    /// Where the decoder has to start for this picture: in its middle, so that no rounding leads to the one before.
    func entry(to index: Int) -> CMTime {
        guard index > 0 else { return begin }
        return zero + CMTime(value: pictures[index].start + pictures[index].duration / 2, timescale: timescale)
    }

    /// How many pictures the decoder goes through before this one. A part of the edit list may begin far behind the
    /// keyframe, and then they are not among `pictures`.
    func picturesFromKeyframe(to index: Int) -> Int {
        let entry = entries[entries.partitioningIndex { $0 > index } - 1]
        let part = parts[parts.partitioningIndex { $0.first > index } - 1]
        return index - entry + (entry == part.first ? part.lead : 0)
    }

    /// Where the part of the edit list ends in which this picture is shown. Behind the last one nothing comes.
    func endOfPart(with index: Int) -> CMTime {
        let next = parts.partitioningIndex { $0.first > index }
        return next < parts.count ? parts[next - 1].end : .positiveInfinity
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

/// Runs an `AVAssetReader` on a queue of its own, because it blocks while it decodes. Not for more than one task.
final class PictureReader: @unchecked Sendable {
    struct Decoded: @unchecked Sendable {
        let time: CMTime
        let pixelBuffer: CVPixelBuffer
    }

    private enum Fetched {
        case picture(Decoded), nothing, end
    }

    private let queue = DispatchQueue(label: "reframe.decoder", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private let asset: AVURLAsset
    private let trackID: CMPersistentTrackID
    private let range: CMTimeRange
    private let pixelFormat: OSType
    private var track: AVAssetTrack?
    /// For the next fetch, in seconds. The first one takes longer.
    private var limit: Int
    /// Only on the queue.
    private var decoder: Decoder?

    init(asset: AVURLAsset, track: CMPersistentTrackID, range: CMTimeRange, pixelFormat: OSType, limit: Int) {
        self.asset = asset
        trackID = track
        self.range = range
        self.pixelFormat = pixelFormat
        self.limit = limit
    }

    /// The next picture in the order they are shown, nil after the last one. Not to be called again after an error.
    func next() async throws -> Decoded? {
        if track == nil { track = try await asset.loadTrack(withTrackID: trackID) }
        let (onFetch, isLeftOut) = (FrameSource.onFetch, FrameSource.isLeftOut)
        while true {
            try Task.checkCancellation()
            let fetched = try await queue.call(limit: limit) { [self] in
                do {
                    try onFetch?()
                    guard let track else { throw CocoaError(.fileReadCorruptFile) }
                    let decoder = try self.decoder ?? Decoder(asset, track, range, pixelFormat)
                    self.decoder = decoder
                    guard let sample = decoder.output.copyNextSampleBuffer() else {
                        if decoder.reader.status == .failed { throw decoder.reader.error ?? CocoaError(.fileReadUnknown) }
                        return Fetched.end
                    }
                    guard let buffer = sample.imageBuffer, isLeftOut?(sample.presentationTimeStamp) != true else { return .nothing }
                    return .picture(Decoded(time: sample.presentationTimeStamp, pixelBuffer: buffer))
                } catch {
                    decoder = nil
                    throw error
                }
            }
            limit = ReaderHangs.limit
            switch fetched {
            case .picture(let decoded): return decoded
            case .nothing: continue
            case .end: return nil
            }
        }
    }

    private final class Decoder {
        let reader: AVAssetReader
        let output: AVAssetReaderTrackOutput

        init(_ asset: AVAsset, _ track: AVAssetTrack, _ range: CMTimeRange, _ pixelFormat: OSType) throws {
            reader = try AVAssetReader(asset: asset)
            output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                kCVPixelBufferMetalCompatibilityKey as String: true,
            ])
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { throw CocoaError(.fileReadCorruptFile) }
            reader.add(output)
            reader.timeRange = range
            guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        }

        deinit { reader.cancelReading() }
    }
}
