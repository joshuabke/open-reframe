// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import VideoToolbox
@testable import ReframeCore

/// A film for measuring: its pictures are painted value by value, in any format, with any tags and sound.
/// TestVideo draws ordinary pictures.
struct TestFilm {
    var width = 320
    var height = 180
    var pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    /// H.264 for 8 bit and HEVC for 10 bit without it.
    var codec: AVVideoCodecType?
    var tags = ColorTags.rec709
    var chromaLocation: String?
    var transform = CGAffineTransform.identity
    /// What a film in PQ may say about the display it was made on, and about its brightest places.
    var mastering: Data?
    var lightLevel: Data?
    var video: TestVideo
    var sounds: [Sound] = []

    struct Sound {
        /// In seconds, on the clock of the pictures.
        var start = 0.0
        var end: Double
        var channels = 1
        var isAAC = false
        var isEnabled = true
        /// What the channels are. Without it mono, stereo, or nothing known.
        var layout: AudioChannelLayoutTag?
        var value: (Double, Int) -> Double
    }

    func write(to url: URL, paint: (Int, CVPixelBuffer) -> Void) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.movieTimeScale = video.timescale
        let codec = codec ?? (PlaneFormat(pixelFormat)!.depth > 8 ? .hevc : .h264)
        var settings: [String: Any] = [AVVideoCodecKey: codec, AVVideoWidthKey: width, AVVideoHeightKey: height]
        if codec == .h264 || codec == .hevc {
            settings[AVVideoCompressionPropertiesKey] = [
                AVVideoProfileLevelKey: codec == .hevc ? kVTProfileLevel_HEVC_Main10_AutoLevel as String : AVVideoProfileLevelH264HighAutoLevel,
                AVVideoAverageBitRateKey: max(2_000_000, width * height * 40), AVVideoMaxKeyFrameIntervalKey: 24,
            ]
        }
        if var compression = settings[AVVideoCompressionPropertiesKey] as? [String: Any], tags.isPQ {
            compression[kVTCompressionPropertyKey_MasteringDisplayColorVolume as String] = mastering
            compression[kVTCompressionPropertyKey_ContentLightLevelInfo as String] = lightLevel
            settings[AVVideoCompressionPropertiesKey] = compression
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.mediaTimeScale = video.timescale
        input.transform = transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
        writer.add(input)
        let end = video.ticks[video.count]
        let sounds = try sounds.map { sound in
            let time = { (seconds: Double) in CMTime(value: Int64((seconds * 48000).rounded()), timescale: 48000) }
            let track = try TestSound(start: time(sound.start), end: time(sound.end), channels: sound.channels, isAAC: sound.isAAC, layout: sound.layout, value: sound.value)
            track.input.marksOutputTrackAsEnabled = sound.isEnabled
            writer.add(track.input)
            return track
        }
        guard writer.startWriting() else { throw writer.error ?? TestVideo.Failure(description: "cannot write") }
        writer.startSession(atSourceTime: video.time(video.shown?.lowerBound ?? 0))
        for number in 0 ..< video.count {
            let picture = makePicture(width, height, pixelFormat)
            paint(number, picture)
            tags.mark(picture)
            if let chromaLocation {
                CVBufferSetAttachment(picture, kCVImageBufferChromaLocationTopFieldKey, chromaLocation as CFString, .shouldPropagate)
            }
            try await writer.wait {
                if input.isReadyForMoreMediaData { return true }
                for sound in sounds { _ = try sound.appendIfReady() }
                return false
            }
            guard adaptor.append(picture, withPresentationTime: video.time(video.ticks[number])) else {
                throw writer.error ?? TestVideo.Failure(description: "picture \(number) not taken")
            }
        }
        input.markAsFinished()
        try await writer.wait { try sounds.map { try !$0.appendIfReady() }.allSatisfy { $0 } }
        writer.endSession(atSourceTime: video.time(video.shown?.upperBound ?? end))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? TestVideo.Failure(description: "not finished") }
    }
}

func makePicture(_ width: Int, _ height: Int, _ pixelFormat: OSType) -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, width, height, pixelFormat, [
        kCVPixelBufferIOSurfacePropertiesKey: [String: Any](), kCVPixelBufferMetalCompatibilityKey: true,
    ] as CFDictionary, &buffer)
    return buffer!
}

extension CVPixelBuffer {
    /// Writes one plane in codes: brightness, or Cb and Cr.
    func paint(_ plane: Int, _ value: (_ x: Int, _ y: Int) -> (Double, Double)) {
        let depth = PlaneFormat(CVPixelBufferGetPixelFormatType(self))!.depth
        CVPixelBufferLockBaseAddress(self, [])
        defer { CVPixelBufferUnlockBaseAddress(self, []) }
        let base = CVPixelBufferGetBaseAddressOfPlane(self, plane)!, stride = CVPixelBufferGetBytesPerRowOfPlane(self, plane)
        for y in 0 ..< CVPixelBufferGetHeightOfPlane(self, plane) {
            let row = base + y * stride
            for x in 0 ..< CVPixelBufferGetWidthOfPlane(self, plane) {
                let codes = value(x, y)
                for channel in 0 ... plane {
                    let code = channel == 0 ? codes.0 : codes.1, index = x * (plane + 1) + channel
                    if depth == 8 {
                        row.storeBytes(of: UInt8(code.rounded()), toByteOffset: index, as: UInt8.self)
                    } else {
                        row.storeBytes(of: UInt16(code.rounded()) << (16 - depth), toByteOffset: 2 * index, as: UInt16.self)
                    }
                }
            }
        }
    }

    /// One colour everywhere.
    func fill(_ y: Double, _ cb: Double, _ cr: Double) {
        paint(0) { _, _ in (y, 0) }
        paint(1) { _, _ in (cb, cr) }
    }

    /// Reads one channel in codes: 0 is brightness, 1 is Cb, 2 is Cr.
    /// - Parameter every: only each so many-th sample, across and down.
    func values(_ channel: Int, every: Int = 1) -> Values {
        let depth = PlaneFormat(CVPixelBufferGetPixelFormatType(self))!.depth, plane = min(channel, 1)
        CVPixelBufferLockBaseAddress(self, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(self, .readOnly) }
        let base = CVPixelBufferGetBaseAddressOfPlane(self, plane)!, stride = CVPixelBufferGetBytesPerRowOfPlane(self, plane)
        let (width, height) = (CVPixelBufferGetWidthOfPlane(self, plane) / every, CVPixelBufferGetHeightOfPlane(self, plane) / every)
        let (step, offset, unit) = (every * (plane + 1), plane == 0 ? 0 : channel - 1, Double(1 << (16 - depth)))
        var codes = [Double](repeating: 0, count: width * height)
        for y in 0 ..< height {
            let row = base + y * every * stride
            for x in 0 ..< width {
                let index = x * step + offset
                codes[y * width + x] = depth == 8 ? Double(row.load(fromByteOffset: index, as: UInt8.self)) : Double(row.load(fromByteOffset: 2 * index, as: UInt16.self)) / unit
            }
        }
        return Values(width: width, height: height, codes: codes)
    }
}

struct Values {
    let width: Int
    let height: Int
    let codes: [Double]

    subscript(x: Int, y: Int) -> Double { codes[y * width + x] }

    /// Centre of a spot on an even background, counted in samples. What differs less than `noise` from it does not count.
    func spot(on background: Double, noise: Double = 0) -> (x: Double, y: Double) {
        var (sum, sumX, sumY) = (0.0, 0.0, 0.0)
        for y in 0 ..< height {
            for x in 0 ..< width {
                let value = codes[y * width + x] - background
                guard abs(value) > noise else { continue }
                sum += value
                sumX += value * Double(x)
                sumY += value * Double(y)
            }
        }
        return (sumX / sum, sumY / sum)
    }
}

/// The sound of a film as a player hears it, by the clock of the film.
struct Heard {
    var channels: [[Float]] = []
    static let rate = 48000

    init(_ url: URL) async throws { try await self.init(AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])) }

    init(_ asset: AVAsset) async throws {
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return }
        let count = Int(try await track.load(.formatDescriptions)[0].audioStreamBasicDescription!.mChannelsPerFrame)
        channels = Array(repeating: [Float](repeating: 0, count: Int(try await asset.load(.duration).seconds * Double(Self.rate)) + Self.rate), count: count)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: Self.rate,
        ])
        reader.add(output)
        guard reader.startReading() else { throw reader.error! }
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let start = Int((sample.presentationTimeStamp.seconds * Double(Self.rate)).rounded())
            var values = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: values.count * 4, destination: &values)
            for (index, value) in values.enumerated() {
                let position = start + index / count
                if channels[0].indices.contains(position) { channels[index % count][position] = value }
            }
        }
        guard reader.status == .completed else { throw reader.error! }
    }

    /// When it gets loud after a tenth of a second of silence.
    var clicks: [Double] {
        var (found, last) = ([Double](), -Self.rate)
        for (index, value) in (channels.first ?? []).enumerated() where abs(value) > 0.2 {
            if index - last > Self.rate / 10 { found.append(Double(index) / Double(Self.rate)) }
            last = index
        }
        return found
    }

    /// Strength of a tone, 0 to about 1, over a second in the middle.
    func strength(of frequency: Double, in channel: Int) -> Double {
        let samples = channels[channel][24000 ..< 72000]
        var (a, b) = (0.0, 0.0)
        for (index, value) in samples.enumerated() {
            let angle = 2 * Double.pi * frequency * Double(index) / Double(Self.rate)
            a += Double(value) * cos(angle)
            b += Double(value) * sin(angle)
        }
        return 2 * (a * a + b * b).squareRoot() / Double(samples.count)
    }
}
