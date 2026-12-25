// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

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
    /// `PictureDrawing` gives them.
    var ofProxy: SourceFacts {
        let shape = ProxyShape(self)
        var facts = self
        (facts.width, facts.height, facts.pixelWidth, facts.pixelHeight) = (shape.width, shape.height, 1, 1)
        (facts.codec, facts.bitDepth, facts.chroma, facts.isFullRange) = ("avc1", 8, .half, false)
        facts.chromaLocation = kCVImageBufferChromaLocation_Left as String
        if colorTags.isHDR {
            let tags = ColorTags.rec709
            (facts.colorPrimaries, facts.transferFunction, facts.yCbCrMatrix) = (tags.primaries, tags.transfer, tags.matrix)
        }
        return facts
    }
}

/// Writes one piece of the Proxy: draws every picture smaller and in 8 bit, and encodes it. It works on a queue
/// of its own, because most of its calls block. Every frame is started first and written later, in the same order, so
/// that others can be decoded while the GPU draws.
actor PieceWriter {
    private let queue = DispatchSerialQueue(label: "proxy.writer", qos: .userInitiated, autoreleaseFrequency: .workItem)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let drawing: PictureDrawing
    /// From the picture of the Proxy to the small one.
    private let shrinking: PictureDrawing
    private let smallPool: CVPixelBufferPool
    private let rate: FrameRate
    private let first: Int
    private let times: PassTimes?
    /// For measuring only.
    private let writesFilm: Bool
    private let extra: (@Sendable (CVPixelBuffer) throws -> Void)?
    /// Started and not written yet, the oldest first.
    private var pending: [(frame: Frame, buffer: CVPixelBuffer, small: CVPixelBuffer, drawing: PictureDrawing.Pending)] = []
    /// The frame after the last one written.
    private var end: Int

    /// - Parameter first: number of the frame the piece begins with.
    init(url: URL, facts: SourceFacts, rate: FrameRate, first: Int, _ method: PassMethod = PassMethod()) throws {
        (self.rate, self.first, times, writesFilm, extra, end) = (rate, first, method.times, method.writesFilms, method.extra, first)
        let shape = ProxyShape(facts)
        // The film is turned for display, not its pictures.
        var stored = facts
        (stored.rotation, stored.isMirrored) = (0, false)
        drawing = try PictureDrawing(stored, to: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, isQuick: method.isQuick)
        shrinking = try PictureDrawing(stored.ofProxy, to: SmallPicture.pixelFormat, isQuick: true)
        let (width, height) = SmallPicture.size(of: shape.width, shape.height)
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, [
            kCVPixelBufferPixelFormatTypeKey: SmallPicture.pixelFormat, kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
            kCVPixelBufferIOSurfacePropertiesKey: [String: Any](), kCVPixelBufferMetalCompatibilityKey: true,
        ] as CFDictionary, &pool)
        guard let pool else { throw CocoaError(.featureUnsupported) }
        smallPool = pool
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // A frame lasts a whole number of ticks, also in the movie around the pictures.
        let timescale = rate.numerator * max(1, 600 / rate.numerator)
        writer.movieTimeScale = timescale
        let pixelsPerSecond = Double(shape.width * shape.height) * 30 * (rate.framesPerSecond / 30).squareRoot()
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: shape.width, AVVideoHeightKey: shape.height,
            // Nothing about colour: the encoder takes that from the pictures.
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
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](), kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        writer.add(input)

        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
    }

    /// Lets the GPU draw the next frame and does not wait for it.
    func start(_ frame: Frame) throws {
        var (buffer, small) = (CVPixelBuffer?.none, CVPixelBuffer?.none)
        if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
        CVPixelBufferPoolCreatePixelBuffer(nil, smallPool, &small)
        guard let buffer, let small else { throw failure }
        let whole = Crop(cx: 0.5, cy: 0.5, w: 1, h: 1)
        pending.append((frame, buffer, small, try drawing.start(frame.pixelBuffer, whole, into: buffer, then: (shrinking, small))))
    }

    /// Hands the oldest started frame to the encoder and gives it back with its small picture for the search for Cuts.
    func write() async throws -> (frame: Frame, small: SmallPicture) {
        let (frame, buffer, smallBuffer, drawing) = pending.removeFirst()
        var start = ContinuousClock.now
        try drawing.wait()
        times?.add(.drawing, since: &start)
        times?.add(.gpu, drawing.seconds)
        let small = SmallPicture(smallBuffer)
        try extra?(buffer)
        times?.add(.shrinking, since: &start)
        if writesFilm || frame.number == first { try await encode(buffer, frame.number) }
        times?.add(.encoding, since: &start)
        end = frame.number + 1
        return (frame, small)
    }

    private func encode(_ buffer: CVPixelBuffer, _ number: Int) async throws {
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw failure }
            try await Task.sleep(for: .milliseconds(1))
        }
        guard adaptor.append(buffer, withPresentationTime: time(number)) else { throw failure }
    }

    /// For measuring only: a piece of `count` frames that shows these few again and again.
    /// - Returns: the seconds the encoder took.
    func writeAgain(_ frames: FrameSource, _ count: Int) async throws -> Double {
        var drawn: [CVPixelBuffer] = []
        for try await frame in frames {
            try start(frame)
            let (_, buffer, _, drawing) = pending.removeFirst()
            try drawing.wait()
            drawn.append(buffer)
        }
        let start = ContinuousClock.now
        for number in 0 ..< count { try await encode(drawn[number % drawn.count], first + number) }
        end = first + count
        try await finish()
        return (ContinuousClock.now - start) / .seconds(1)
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
