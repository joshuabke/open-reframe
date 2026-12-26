// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import VideoToolbox

/// Size and direction of the Proxy.
struct ProxyShape: Equatable, Sendable {
    static let longSide = 1920.0

    /// Stored picture. Its pixels are square, and like the Source it is turned only for display.
    let width: Int
    let height: Int
    let transform: CGAffineTransform

    init(_ facts: SourceFacts) {
        let pixel = Double(facts.pixelWidth) / Double(facts.pixelHeight)
        // Pixels that are not square are stretched, not squeezed.
        let (width, height) = (Double(facts.width) * max(1, pixel), Double(facts.height) * max(1, 1 / pixel))
        let scale = min(1, Self.longSide / max(width, height))
        let even = { (length: Double) in max(16, 2 * Int(length * scale / 2 + 0.001)) }
        (self.width, self.height) = (even(width), even(height))
        transform = CGAffineTransform(scaleX: facts.isMirrored ? -1 : 1, y: 1)
            .concatenating(CGAffineTransform(rotationAngle: CGFloat(facts.rotation) * .pi / 180))
    }
}

extension SourceFacts {
    /// What the pictures of the Proxy are: stored and turned like those of the Source, smaller, and in the colours
    /// `PictureDrawing` gives them. HDR takes 10 bit, and those take HEVC.
    /// - Parameter isHDR: as `ProxyPlan` says. False for an older Proxy, also if the Source is in HDR.
    func ofProxy(isHDR: Bool) -> SourceFacts {
        let shape = ProxyShape(self)
        var facts = self
        (facts.width, facts.height, facts.pixelWidth, facts.pixelHeight) = (shape.width, shape.height, 1, 1)
        (facts.codec, facts.bitDepth, facts.chroma, facts.isFullRange) = (isHDR ? "hvc1" : "avc1", isHDR ? 10 : 8, .half, false)
        facts.chromaLocation = kCVImageBufferChromaLocation_Left as String
        if becomesRec709(in: facts.bitDepth) {
            let tags = ColorTags.rec709
            (facts.colorPrimaries, facts.transferFunction, facts.yCbCrMatrix) = (tags.primaries, tags.transfer, tags.matrix)
        }
        return facts
    }
}

/// Writes one piece of the Proxy: draws every picture smaller, in 8 bit or in HDR, and encodes it. It works on a queue of
/// its own, because most of its calls block.
actor PieceWriter {
    private let queue = DispatchSerialQueue(label: "proxy.writer", qos: .userInitiated, autoreleaseFrequency: .workItem)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let drawing: PictureDrawing
    /// For the search for Cuts.
    private let plain: PlainPictures
    private let rate: FrameRate
    private let first: Int
    /// The frame after the last one written.
    private var end: Int

    /// Encoding takes longer than drawing, and nobody shall wait for it. But an encoder that does not know this wish must not
    /// be asked: the film would fail.
    private static let hurry = kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality as String
    private static let canHurry: Bool = {
        var known: CFDictionary?
        VTCopySupportedPropertyDictionaryForEncoder(
            width: Int32(ProxyShape.longSide), height: 1080, codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
            encoderIDOut: nil, supportedPropertiesOut: &known
        )
        return (known as? [String: Any])?[hurry] != nil
    }()

    /// - Parameter first: number of the frame the piece begins with.
    init(url: URL, facts: SourceFacts, rate: FrameRate, first: Int) throws {
        (self.rate, self.first, end) = (rate, first, first)
        let (shape, film) = (ProxyShape(facts), facts.ofProxy(isHDR: facts.isHDR))
        // The film is turned for display, not its pictures.
        var stored = facts
        (stored.rotation, stored.isMirrored) = (0, false)
        drawing = try PictureDrawing(stored, to: film.pixelFormat)
        plain = try PlainPictures(film)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // A frame lasts a whole number of ticks, also in the movie around the pictures.
        let timescale = rate.numerator * max(1, 600 / rate.numerator)
        writer.movieTimeScale = timescale
        let pixelsPerSecond = Double(shape.width * shape.height) * 30 * (rate.framesPerSecond / 30).squareRoot()
        var compression: [String: Any] = [
            AVVideoProfileLevelKey: film.isHDR ? kVTProfileLevel_HEVC_Main10_AutoLevel as String : AVVideoProfileLevelH264HighAutoLevel,
            AVVideoAverageBitRateKey: Int(pixelsPerSecond / 10),
            // Two keyframes a second, and no picture that waits for a later one: the editor jumps a lot.
            AVVideoMaxKeyFrameIntervalKey: max(1, Int(rate.framesPerSecond / 2)),
            AVVideoAllowFrameReorderingKey: false,
        ]
        if film.isHDR, Self.canHurry { compression[Self.hurry] = true }
        let settings: [String: Any] = [
            AVVideoCodecKey: film.isHDR ? AVVideoCodecType.hevc : .h264, AVVideoWidthKey: shape.width, AVVideoHeightKey: shape.height,
            // Nothing about colour: the encoder takes that from the pictures.
            AVVideoCompressionPropertiesKey: compression,
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw CocoaError(.featureUnsupported) }
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.mediaTimeScale = timescale
        input.transform = shape.transform
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: film.pixelFormat,
            kCVPixelBufferWidthKey as String: shape.width, kCVPixelBufferHeightKey as String: shape.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](), kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        writer.add(input)

        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
    }

    /// Adds the next frame and gives back the small picture of it for the search for Cuts.
    func append(_ frame: Frame) async throws -> SmallPicture {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw failure }
            try await Task.sleep(for: .milliseconds(1))
        }
        var buffer: CVPixelBuffer?
        if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
        guard let buffer else { throw failure }
        try drawing.draw(frame.pixelBuffer, Crop(cx: 0.5, cy: 0.5, w: 1, h: 1), into: buffer)
        let small = try SmallPicture(plain.plain(buffer))
        guard adaptor.append(buffer, withPresentationTime: time(frame.number)) else { throw failure }
        end = frame.number + 1
        return small
    }

    func finish() async throws {
        input.markAsFinished()
        writer.endSession(atSourceTime: time(end))
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure }
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
    }

    /// Every piece starts at zero.
    private func time(_ frame: Int) -> CMTime { CMTime(value: Int64(frame - first) * Int64(rate.denominator), timescale: rate.numerator) }

    private var failure: any Error { writer.error ?? CocoaError(.fileWriteUnknown) }
}
