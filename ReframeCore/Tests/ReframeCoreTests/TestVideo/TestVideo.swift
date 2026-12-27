// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import CoreImage
import VideoToolbox
@testable import ReframeCore

/// Recipe for a generated video. Every picture carries its number as blocks at the lower edge, see NumberStrip.
struct TestVideo: Sendable {
    var width = 320
    var height = 180
    var codec = AVVideoCodecType.h264
    var profile: String?
    /// Groups of pictures that depend on each other may reach over a keyframe: some pictures stored after it are shown
    /// before it and need the group before.
    var hasOpenGroups = false
    /// Pictures from one keyframe to the next at most. With 1 every picture is one.
    var keyframeInterval = 48
    var pixelAspect = (across: 1, down: 1)
    /// Clockwise turn for display.
    var rotation = 0
    /// HLG or PQ, in HEVC with 10 bit. What is white in the scenes is twice as bright as white on paper then.
    var hdr: ColorTags?

    var timescale: Int32
    /// Start of every picture in ticks, and the end of the last one.
    var ticks: [Int64]
    /// The part the edit list shows, in ticks. Nil is everything.
    var shown: Range<Int64>?
    /// Start of the sound in ticks.
    var soundStart: Int64?

    var scenes = [Scene(length: .max)]
    /// The strip stays bright in a fade, so videos for the search for black leave it out.
    var isNumbered = true

    var count: Int { ticks.count - 1 }

    /// Pictures at a constant rate, rounded to the time base as cameras do.
    static func constant(_ rate: (Int64, Int64), timescale: Int32, count: Int) -> TestVideo {
        TestVideo(timescale: timescale, ticks: (0 ... Int64(count)).map { roundedTick($0, rate, timescale) })
    }

    static func roundedTick(_ number: Int64, _ rate: (Int64, Int64), _ timescale: Int32) -> Int64 {
        let (a, b) = (2 * number * rate.1 * Int64(timescale) + rate.0, 2 * rate.0)
        return a / b
    }

    func time(_ tick: Int64) -> CMTime { CMTime(value: tick, timescale: timescale) }

    // MARK: Writing

    struct Failure: Error, CustomStringConvertible { var description: String }

    func write(to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.movieTimeScale = timescale
        let (codec, profile) = hdr == nil ? (codec, profile) : (.hevc, kVTProfileLevel_HEVC_Main10_AutoLevel as String)

        var compression: [String: Any] = [:]
        if codec == .h264 || codec == .hevc {
            compression[AVVideoAllowFrameReorderingKey] = true
            compression[AVVideoMaxKeyFrameIntervalKey] = keyframeInterval
            compression[AVVideoAverageBitRateKey] = width * height * 12
            compression[AVVideoProfileLevelKey] = profile
            if hasOpenGroups { compression[kVTCompressionPropertyKey_AllowOpenGOP as String] = true }
        }
        if pixelAspect != (1, 1) {
            compression[AVVideoPixelAspectRatioKey] = [
                AVVideoPixelAspectRatioHorizontalSpacingKey: pixelAspect.across,
                AVVideoPixelAspectRatioVerticalSpacingKey: pixelAspect.down,
            ]
        }
        var settings: [String: Any] = [
            AVVideoCodecKey: codec, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: hdr?.primaries ?? AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: hdr?.transfer ?? AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: hdr?.matrix ?? AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
        if !compression.isEmpty { settings[AVVideoCompressionPropertiesKey] = compression }
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
            throw Failure(description: "no encoder for \(codec.rawValue) \(width)x\(height)")
        }
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        video.mediaTimeScale = timescale
        video.transform = CGAffineTransform(rotationAngle: CGFloat(rotation) * .pi / 180)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: hdr == nil ? kCVPixelFormatType_32BGRA : kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(video)

        var sound: TestSound?
        if let soundStart {
            sound = try TestSound(start: time(soundStart), end: time(shown?.upperBound ?? ticks[count]))
            writer.add(sound!.input)
        }
        guard writer.startWriting() else { throw writer.error ?? Failure(description: "cannot write") }
        writer.startSession(atSourceTime: time(shown?.lowerBound ?? ticks[0]))

        let painter = Painter(width: width, height: height, scenes: scenes, isNumbered: isNumbered, rotation: rotation)
        let light = try hdr.map { try Light($0, width, height) }
        for number in 0 ..< count {
            // The writer takes pictures only as long as the sound keeps up, and the other way round.
            try await writer.wait {
                if video.isReadyForMoreMediaData { return true }
                _ = try sound?.appendIfReady()
                return false
            }
            guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? Failure(description: "no buffers") }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw Failure(description: "no buffer") }
            try painter.draw(number, into: light?.canvas ?? buffer)
            light?.render(into: buffer)
            guard adaptor.append(buffer, withPresentationTime: time(ticks[number])) else {
                throw writer.error ?? Failure(description: "picture \(number) not taken")
            }
        }
        video.markAsFinished()
        if let sound {
            try await writer.wait { try !sound.appendIfReady() }
        }
        writer.endSession(atSourceTime: time(shown?.upperBound ?? ticks[count]))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure(description: "not finished") }
    }

    /// Turns what the painter draws into HDR.
    private struct Light {
        let canvas: CVPixelBuffer
        private let tags: ColorTags
        private let context = CIContext(options: [.cacheIntermediates: false])

        init(_ tags: ColorTags, _ width: Int, _ height: Int) throws {
            var canvas: CVPixelBuffer?
            CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &canvas)
            guard let canvas else { throw Failure(description: "no canvas") }
            (self.canvas, self.tags) = (canvas, tags)
        }

        func render(into buffer: CVPixelBuffer) {
            let picture = CIImage(cvPixelBuffer: canvas, options: [.colorSpace: CGColorSpace(name: CGColorSpace.itur_709)!])
            tags.mark(buffer)
            context.render(picture.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 1]), to: buffer, bounds: picture.extent, colorSpace: tags.colorSpace)
        }
    }

    /// Writes the video to a folder that is deleted afterwards.
    @discardableResult func use<Result>(_ body: (URL) async throws -> Result) async throws -> Result {
        try await withTemporaryFolder { folder in
            let url = folder.appendingPathComponent("test.mov")
            try await write(to: url)
            return try await body(url)
        }
    }
}

func withTemporaryFolder<Result>(_ body: (URL) async throws -> Result) async throws -> Result {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("reframe-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await body(folder)
}

extension AVAssetWriter {
    func wait(until isDone: () throws -> Bool) async throws {
        while try !isDone() {
            guard status == .writing else { throw error ?? TestVideo.Failure(description: "writer stopped") }
            try await Task.sleep(for: .milliseconds(1))
        }
    }
}

/// Generated sound, uncompressed unless AAC is asked for: an encoder adds a lead-in.
final class TestSound {
    let input: AVAssetWriterInput
    private let format: CMAudioFormatDescription
    private let end: Int64
    private var position: Int64
    private let channels: Int
    private let value: (Double, Int) -> Double
    static let rate: Int32 = 48000

    /// - Parameter value: at a time in seconds and in a channel, -1 to 1.
    init(
        start: CMTime, end: CMTime, channels: Int = 1, isAAC: Bool = false, layout tag: AudioChannelLayoutTag? = nil,
        value: @escaping (Double, Int) -> Double = { time, _ in 0.25 * sin(time * 440 * 2 * .pi) }
    ) throws {
        (self.channels, self.value) = (channels, value)
        position = CMTimeConvertScale(start, timescale: Self.rate, method: .default).value
        self.end = CMTimeConvertScale(end, timescale: Self.rate, method: .default).value
        let bytes = UInt32(2 * channels)
        var stream = AudioStreamBasicDescription(
            mSampleRate: Double(Self.rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytes, mFramesPerPacket: 1, mBytesPerFrame: bytes, mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 16, mReserved: 0
        )
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = tag ?? [1: kAudioChannelLayoutTag_Mono, 2: kAudioChannelLayoutTag_Stereo][channels] ?? kAudioChannelLayoutTag_DiscreteInOrder | UInt32(channels)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &stream, layoutSize: tag == 0 ? 0 : MemoryLayout<AudioChannelLayout>.size, layout: &layout,
            magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format
        )
        guard let format else { throw TestVideo.Failure(description: "no sound format") }
        self.format = format
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: isAAC ? [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.rate, AVNumberOfChannelsKey: channels, AVEncoderBitRateKey: 96000 * channels,
        ] : nil, sourceFormatHint: format)
    }

    /// Hands over a tenth of a second if the writer takes it. False once all of the sound is written. The writer has to
    /// know that at once, or it waits for more sound before it takes the next picture.
    func appendIfReady() throws -> Bool {
        guard position < end else { return false }
        guard input.isReadyForMoreMediaData else { return true }
        let target = min(end, position + Int64(Self.rate) / 10)
        let samples = (position ..< target).flatMap { sample in
            (0 ..< channels).map { Int16(32000 * value(Double(sample) / Double(Self.rate), $0)) }
        }
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: samples.count * 2, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: samples.count * 2, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        )
        guard let block else { throw TestVideo.Failure(description: "no sound buffer") }
        _ = samples.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: $0.count)
        }
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: samples.count / channels,
            presentationTimeStamp: CMTime(value: position, timescale: Self.rate), packetDescriptions: nil, sampleBufferOut: &sample
        )
        guard let sample, input.append(sample) else { throw TestVideo.Failure(description: "sound not taken") }
        position = target
        if position == end { input.markAsFinished() }
        return true
    }
}
