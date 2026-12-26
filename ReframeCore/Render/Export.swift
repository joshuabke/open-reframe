// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import VideoToolbox

public enum ExportError: Error {
    /// They are not one behind the other, one is empty, or they lie outside the Source.
    case invalidShots
    /// This device has no encoder for a film of this kind and size.
    case notEncodable(Export.Codec, width: Int, height: Int)
    /// The film would take the place of the Source.
    case overwritesSource
    /// Known before anything is written. In bytes.
    case notEnoughSpace(needed: Int, available: Int)
    /// The disk became full on the way.
    case diskFull
    /// The Source has sound that this device cannot read or write.
    case unreadableSound((any Error)?)
}

/// A finished film from the frames of the Source and the Crop of each Shot.
public struct Export: Sendable {
    /// What is drawn from one Cut to the next.
    public struct Shot: Sendable {
        /// On the Timeline of the whole Source.
        public var frames: Range<Int>
        public var framing: Framing

        public init(frames: Range<Int>, framing: Framing) {
            (self.frames, self.framing) = (frames, framing)
        }
    }

    public enum Size: String, Codable, Sendable {
        /// The short side has 1080 pixels.
        case social
        /// The pixels of the largest Crop.
        case maximum
    }

    public enum Codec: String, Codable, Sendable {
        /// 8 bit.
        case h264
        /// 10 bit.
        case hevc

        var depth: Int { self == .h264 ? 8 : 10 }
    }

    public struct Result: Equatable, Sendable {
        public var frames: Int
        public var sound: SoundHandling
    }

    public enum SoundHandling: String, Codable, Sendable { case none, copied, encoded }

    public let width: Int
    public let height: Int
    /// HEVC also if H.264 was asked for and the film is too large for it.
    public let codec: Codec
    let source: Source
    let shots: [Shot]
    let formula: CropFormula

    /// - Parameter shots: one behind the other. Together they are the Range that is exported.
    /// - Parameter targetRatio: width to height.
    /// - Parameter vmax: highest speed of a Movement, see `CropFormula`.
    public init(_ source: Source, shots: [Shot], targetRatio: Double, vmax: Double = 0.5, size: Size = .social, codec: Codec = .h264) throws {
        guard let first = shots.first, let last = shots.last, first.frames.lowerBound >= 0, last.frames.upperBound <= source.timeline.length,
              shots.allSatisfy({ !$0.frames.isEmpty }), zip(shots, shots.dropFirst()).allSatisfy({ $0.frames.upperBound == $1.frames.lowerBound })
        else { throw ExportError.invalidShots }
        (self.source, self.shots) = (source, shots)
        let rate = source.timeline.rate
        (width, height) = Self.pixels(source.facts, targetRatio, size)
        self.codec = codec == .h264 && Self.fitsH264(width, height, rate) ? .h264 : .hevc
        // Even sides change the ratio a little. The Crop takes the ratio of the film, so no picture is distorted, and
        // in "Maximum" a pixel of the Source stays a pixel.
        formula = CropFormula(sourceRatio: source.facts.aspectRatio, targetRatio: Double(width) / Double(height), rate: rate, vmax: vmax)
    }

    /// The frames of the Source that are exported.
    public var range: Range<Int> { shots[0].frames.lowerBound ..< shots[shots.count - 1].frames.upperBound }

    static func pixels(_ facts: SourceFacts, _ targetRatio: Double, _ size: Size) -> (width: Int, height: Int) {
        switch size {
        case .social:
            let even = { (length: Double) in 2 * Int((length / 2).rounded()) }
            return targetRatio < 1 ? (1080, even(1080 / targetRatio)) : (even(1080 * targetRatio), 1080)
        case .maximum:
            // Pixels that are not square are stretched, not squeezed.
            let pixel = Double(facts.pixelWidth) / Double(facts.pixelHeight)
            var (width, height) = (Double(facts.width) * max(1, pixel), Double(facts.height) * max(1, 1 / pixel))
            if facts.rotation % 180 != 0 { swap(&width, &height) }
            let even = { (length: Double) in max(2, 2 * Int(length / 2 + 0.001)) }
            return (even(min(width, height * targetRatio)), even(min(height, width / targetRatio)))
        }
    }

    /// Level 5.2, the highest that phones play, and the longest side Apple's encoders take.
    static func fitsH264(_ width: Int, _ height: Int, _ rate: FrameRate) -> Bool {
        let blocks = ((width + 15) / 16) * ((height + 15) / 16)
        return max(width, height) <= 4096 && blocks <= 36864 && Double(blocks) * rate.framesPerSecond <= 2_073_600
    }

    /// 8 or 10 bit. The range is that of the Source, unless its HDR becomes Rec.709.
    var pixelFormat: OSType {
        let isFull = source.facts.isFullRange
        return switch codec {
        case .h264 where isFull && !source.facts.becomesRec709(in: codec.depth): kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        case .h264: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        case .hevc: isFull ? kCVPixelFormatType_420YpCbCr10BiPlanarFullRange : kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        }
    }

    /// Generous: the platforms encode the film again.
    var bitsPerSecond: Int {
        let rate = source.timeline.rate.framesPerSecond
        return Int(Double(width * height) * 30 * (rate / 30).squareRoot() * (codec == .h264 ? 0.25 : 0.15))
    }

    /// With some room to spare: the encoder only aims at its bit rate.
    var bytesNeeded: Int {
        let seconds = Double(range.count) / source.timeline.rate.framesPerSecond
        return 1_000_000 + Int(seconds * Double(bitsPerSecond + 320_000) / 8 * 1.15)
    }

    /// Writes the film, MP4. What cannot work is an error before the first frame. If it fails or the task is cancelled
    /// nothing of it stays on the disk, and a film that was at `url` before is still there.
    /// - Parameter progress: gets the number of frames that are done, after every frame.
    public func run(to url: URL, progress: @Sendable (Int) -> Void = { _ in }) async throws -> Result {
        let folder = url.deletingLastPathComponent()
        let draft = folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".draft.mp4")
        guard ![url, draft].contains(where: { $0.isSameFile(as: source.asset.url) }) else { throw ExportError.overwritesSource }
        // Left behind if the system ended the app.
        try? FileManager.default.removeItem(at: draft)
        do {
            try checkSpace(in: folder)
            let timeline = source.timeline
            let times = CMTimeRange(start: timeline.time(of: range.lowerBound), end: timeline.time(of: range.upperBound))
            let sound = try await SoundPlan(source.asset, times)
            let writer = try ExportWriter(self, to: draft, sound: sound)
            do {
                var shot = 0
                for try await frame in source.frames(range) {
                    if frame.number == shots[shot].frames.upperBound { shot += 1 }
                    let (frames, framing) = (shots[shot].frames, shots[shot].framing)
                    let crop = formula.crop(framing.path, zoom: framing.zoom, at: frame.number - frames.lowerBound, of: frames.count)
                    try await writer.append(frame, crop)
                    progress(frame.number - range.lowerBound + 1)
                }
                try await writer.finish()
                try Task.checkCancellation()
            } catch {
                await writer.cancel()
                throw error
            }
            guard rename(draft.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            return Result(frames: range.count, sound: sound.map { $0.isCopied ? .copied : .encoded } ?? .none)
        } catch {
            try? FileManager.default.removeItem(at: draft)
            throw error.isOutOfSpace ? ExportError.diskFull : error
        }
    }

    private func checkSpace(in folder: URL) throws {
        let values = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        // The first one counts what the system can clear away, and is 0 where it does not know that.
        let available = max(Int(values.volumeAvailableCapacityForImportantUsage ?? 0), values.volumeAvailableCapacity ?? 0)
        if available < bytesNeeded { throw ExportError.notEnoughSpace(needed: bytesNeeded, available: available) }
    }
}

extension URL {
    /// The same file on the disk, whatever the path looks like: through a link, or in capitals.
    fileprivate func isSameFile(as other: URL) -> Bool {
        var (one, two) = (stat(), stat())
        return stat(path, &one) == 0 && stat(other.path, &two) == 0 && one.st_dev == two.st_dev && one.st_ino == two.st_ino
    }
}
