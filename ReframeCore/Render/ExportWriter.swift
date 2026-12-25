// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Synchronization
import VideoToolbox

/// Draws the frames and writes them with the sound. It works on a queue of its own, because most of its calls block.
actor ExportWriter {
    private let queue = DispatchSerialQueue(label: "export.writer", qos: .userInitiated, autoreleaseFrequency: .workItem)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// Drawn pictures the encoder may hold. Without a limit the writer collects gigabytes of large ones.
    private static let picturesInFlight = 8

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let sound: SoundTrack?
    private let drawing: PictureDrawing
    private let pool: CVPixelBufferPool
    private let rate: FrameRate
    private let range: Range<Int>

    init(_ export: Export, to url: URL, sound plan: SoundPlan?) throws {
        (rate, range) = (export.source.timeline.rate, export.range)
        let (width, height, codec) = (export.width, export.height, export.codec)
        drawing = try PictureDrawing(export.source.facts, to: export.pixelFormat)
        let attributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: export.pixelFormat, kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
            kCVPixelBufferIOSurfacePropertiesKey: [String: Any](), kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
        guard let pool else { throw CocoaError(.featureUnsupported) }
        self.pool = pool

        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        // A frame lasts a whole number of ticks, also in the movie around the pictures.
        let timescale = rate.numerator * max(1, 600 / rate.numerator)
        writer.movieTimeScale = timescale
        let profile = codec == .h264 ? AVVideoProfileLevelH264HighAutoLevel : kVTProfileLevel_HEVC_Main10_AutoLevel as String
        // No word about colour: the encoder takes the tags of the pictures, also where one is missing.
        let settings: [String: Any] = [
            AVVideoCodecKey: codec == .h264 ? AVVideoCodecType.h264 : .hevc, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: profile, AVVideoAverageBitRateKey: export.bitsPerSecond,
                AVVideoMaxKeyFrameIntervalDurationKey: 2, AVVideoExpectedSourceFrameRateKey: Int(rate.framesPerSecond.rounded()),
            ],
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video),
              Self.canEncode(codec == .h264 ? kCMVideoCodecType_H264 : kCMVideoCodecType_HEVC, profile, attributes, width, height)
        else { throw ExportError.notEncodable(codec, width: width, height: height) }
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.mediaTimeScale = timescale
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
        writer.add(input)
        sound = try plan.map { try SoundTrack($0) }
        if let sound {
            guard writer.canAdd(sound.input) else { throw ExportError.unreadableSound(nil) }
            writer.add(sound.input)
        }
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
    }

    /// What the system says about an encoder is a guess. An encoded picture is a proof.
    private static func canEncode(_ codec: CMVideoCodecType, _ profile: String, _ attributes: [CFString: Any], _ width: Int, _ height: Int) -> Bool {
        var session: VTCompressionSession?
        VTCompressionSessionCreate(
            allocator: nil, width: Int32(width), height: Int32(height), codecType: codec, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &session
        )
        var picture: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, attributes[kCVPixelBufferPixelFormatTypeKey] as! OSType, attributes as CFDictionary, &picture)
        guard let session, let picture else { return false }
        defer { VTCompressionSessionInvalidate(session) }
        guard VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: profile as CFString) == noErr else { return false }
        let isEncoded = Mutex(false)
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: picture, presentationTimeStamp: .zero, duration: .invalid, frameProperties: nil, infoFlagsOut: nil
        ) { status, _, sample in isEncoded.withLock { $0 = status == noErr && sample != nil } }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        return status == noErr && isEncoded.withLock { $0 }
    }

    func append(_ frame: Frame, _ crop: Crop) async throws {
        var free = try freeBuffer()
        while free == nil {
            try await pause()
            free = try freeBuffer()
        }
        guard let buffer = free else { return }
        try autoreleasepool { try drawing.draw(frame.pixelBuffer, crop, into: buffer) }
        while !input.isReadyForMoreMediaData { try await pause() }
        guard adaptor.append(buffer, withPresentationTime: time(frame.number)) else { throw failure }
    }

    func finish() async throws {
        input.markAsFinished()
        while let sound, !sound.isFinished { try await pause() }
        writer.endSession(atSourceTime: time(range.upperBound))
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure }
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
    }

    /// Nil as long as the encoder still holds all it may have.
    private func freeBuffer() throws -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        let limit = [kCVPixelBufferPoolAllocationThresholdKey: Self.picturesInFlight] as CFDictionary
        let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limit, &buffer)
        guard status == kCVReturnSuccess || status == kCVReturnWouldExceedAllocationThreshold else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        return buffer
    }

    /// Between two looks at whether the writer is ready. The time goes to the sound: the writer takes pictures only as
    /// long as the sound keeps up.
    private func pause() async throws {
        guard writer.status == .writing else { throw failure }
        if let sound, sound.isReady, try sound.feed(try await sound.reader.next()?.sample) {
            try Task.checkCancellation()
        } else {
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// The film starts at zero.
    private func time(_ frame: Int) -> CMTime {
        CMTime(value: Int64(frame - range.lowerBound) * Int64(rate.denominator), timescale: rate.numerator)
    }

    private var failure: any Error { writer.error ?? CocoaError(.fileWriteUnknown) }
}
