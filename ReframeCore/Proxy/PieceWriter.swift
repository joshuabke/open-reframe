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

/// Writes one piece of the Proxy: scales every picture, turns it into 8 bit Rec.709 and encodes it. It works on a queue
/// of its own, because most of its calls block.
actor PieceWriter {
    private let queue = DispatchSerialQueue(label: "proxy.writer", qos: .userInitiated, autoreleaseFrequency: .workItem)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let transfer: VTPixelTransferSession
    private let rate: FrameRate
    private let first: Int
    /// The frame after the last one written.
    private var end: Int

    /// - Parameter first: number of the frame the piece begins with.
    init(url: URL, shape: ProxyShape, rate: FrameRate, first: Int) throws {
        (self.rate, self.first, end) = (rate, first, first)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // A frame lasts a whole number of ticks, also in the movie around the pictures.
        let timescale = rate.numerator * max(1, 600 / rate.numerator)
        writer.movieTimeScale = timescale
        let pixelsPerSecond = Double(shape.width * shape.height) * 30 * (rate.framesPerSecond / 30).squareRoot()
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: shape.width, AVVideoHeightKey: shape.height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoAverageBitRateKey: Int(pixelsPerSecond / 10),
                // Two keyframes a second, and no picture that waits for a later one: the editor jumps a lot.
                AVVideoMaxKeyFrameIntervalKey: max(1, Int(rate.framesPerSecond / 2)),
                AVVideoAllowFrameReorderingKey: false,
            ],
        ]
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw CocoaError(.featureUnsupported) }
        input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.mediaTimeScale = timescale
        input.transform = shape.transform
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferWidthKey as String: shape.width, kCVPixelBufferHeightKey as String: shape.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(input)

        var session: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
        guard let session else { throw CocoaError(.featureUnsupported) }
        for (key, value) in [
            (kVTPixelTransferPropertyKey_ScalingMode, kVTScalingMode_Normal),
            (kVTPixelTransferPropertyKey_DestinationColorPrimaries, kCVImageBufferColorPrimaries_ITU_R_709_2),
            (kVTPixelTransferPropertyKey_DestinationTransferFunction, kCVImageBufferTransferFunction_ITU_R_709_2),
            (kVTPixelTransferPropertyKey_DestinationYCbCrMatrix, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
        ] {
            let status = VTSessionSetProperty(session, key: key, value: value)
            guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        }
        transfer = session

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
        let status = VTPixelTransferSessionTransferImage(transfer, from: frame.pixelBuffer, to: buffer)
        guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        let small = try SmallPicture(buffer)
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
