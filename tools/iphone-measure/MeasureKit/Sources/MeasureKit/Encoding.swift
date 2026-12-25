// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import VideoToolbox

/// Writes one video file from pixel buffers.
final class MovieWriter {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let pool: CVPixelBufferPool
    let url: URL

    init(_ spec: ClipSpec, to url: URL, keyframeEvery: Int = Int(ClipSpec.rate)) throws {
        try? FileManager.default.removeItem(at: url)
        self.url = url
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings = spec.outputSettings(keyframeEvery: keyframeEvery)
        (input, adaptor) = try catchingException {
            guard writer.canApply(outputSettings: settings, forMediaType: .video) else {
                throw MeasureError("AVAssetWriter lehnt \(spec.title) ab")
            }
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            input.expectsMediaDataInRealTime = false
            guard writer.canAdd(input) else { throw MeasureError("AVAssetWriter nimmt \(spec.title) nicht an") }
            writer.add(input)
            return (input, AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input))
        }
        self.writer = writer
        pool = try makePool(spec)
        guard writer.startWriting() else { throw writer.error ?? MeasureError("Schreiben beginnt nicht") }
        writer.startSession(atSourceTime: .zero)
    }

    /// An empty picture. Waits while the encoder still holds the last eight: left alone, AVAssetWriter collects
    /// more than 2 GB of 8K pictures, and the system would end the app for our mistake, not for the format.
    func newBuffer() async throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        try await wait {
            buffer = try autoreleasepool { try makeBuffer(pool, atMost: 8) }
            return buffer != nil
        }
        return buffer!
    }

    /// Asks every millisecond. Counted in tries, not in time: the app may be suspended meanwhile.
    private func wait(until isReady: () throws -> Bool) async throws {
        var tries = 0
        while try !isReady() {
            guard writer.status == .writing else { throw writer.error ?? MeasureError("Schreiben abgebrochen") }
            tries += 1
            if tries > 60_000 { throw MeasureError("Der Encoder nimmt seit einer Minute kein Bild mehr an") }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    func append(_ buffer: CVPixelBuffer, frame: Int) async throws {
        try await wait { input.isReadyForMoreMediaData }
        let time = CMTime(value: Int64(frame), timescale: ClipSpec.rate)
        guard autoreleasepool(invoking: { adaptor.append(buffer, withPresentationTime: time) }) else {
            throw writer.error ?? MeasureError("Bild abgelehnt")
        }
    }

    /// Returns the size of the finished file.
    func finish() async throws -> Int64 {
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? MeasureError("Datei wurde nicht fertig") }
        return fileSize(url)
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: url)
    }
}

func fileSize(_ url: URL) -> Int64 {
    ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0
}

func makePool(_ spec: ClipSpec) throws -> CVPixelBufferPool {
    let attributes: [CFString: Any] = [
        kCVPixelBufferPixelFormatTypeKey: spec.pixelFormat,
        kCVPixelBufferWidthKey: spec.width,
        kCVPixelBufferHeightKey: spec.height,
        kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
        kCVPixelBufferMetalCompatibilityKey: true,
    ]
    var pool: CVPixelBufferPool?
    try check(CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool), "Bildspeicher")
    return pool!
}

func makeBuffer(_ pool: CVPixelBufferPool) throws -> CVPixelBuffer {
    guard let buffer = try makeBuffer(pool, atMost: .max) else { throw MeasureError("Bildspeicher ist voll") }
    return buffer
}

/// Nil if `limit` buffers of the pool are in use.
private func makeBuffer(_ pool: CVPixelBufferPool, atMost limit: Int) throws -> CVPixelBuffer? {
    var buffer: CVPixelBuffer?
    let threshold = limit == .max ? nil : [kCVPixelBufferPoolAllocationThresholdKey: limit] as CFDictionary
    let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, threshold, &buffer)
    if status == kCVReturnWouldExceedAllocationThreshold { return nil }
    try check(status, "Bildspeicher")
    for (key, value) in [
        (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2),
        (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
        (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
    ] { CVBufferSetAttachment(buffer!, key, value, .shouldPropagate) }
    return buffer!
}

struct EncodeResult: Sendable {
    var frames: Int
    var seconds: Double
    /// Part of `seconds` spent drawing the test picture.
    var drawing: Double
    var bytes: Int64

    var perSecond: Double { Double(frames) / seconds }
    var megabits: Double { Double(bytes) * 8 / (Double(frames) / Double(ClipSpec.rate)) / 1_000_000 }
}

/// Encodes a test video and measures how fast that goes.
/// - Parameter cuts: the first pictures of new Shots.
@discardableResult
func encodeClip(
    _ spec: ClipSpec, frames: Int, cuts: [Int] = [], to url: URL, progress: @Sendable (Int) -> Void = { _ in }
) async throws -> EncodeResult {
    let drawing = try Drawing()
    let writer = try MovieWriter(spec, to: url)
    var drawingTime = 0.0
    let watch = Stopwatch()
    for frame in 0..<frames {
        do {
            try Task.checkCancellation()
            let buffer = try await writer.newBuffer()
            let watch = Stopwatch()
            try autoreleasepool { try drawing.drawTestPicture(frame, shot: cuts.count { $0 <= frame }, into: buffer) }
            drawingTime += watch.seconds
            try await writer.append(buffer, frame: frame)
        } catch {
            writer.cancel()
            throw StoppedError(frames: frame, underlying: error)
        }
        if frame % 25 == 0 { progress(frame) }
    }
    let bytes: Int64
    do { bytes = try await writer.finish() } catch {
        writer.cancel()
        throw StoppedError(frames: frames, underlying: error)
    }
    return EncodeResult(frames: frames, seconds: watch.seconds, drawing: drawingTime, bytes: bytes)
}

/// Asks VideoToolbox for an encoder of this kind and whether it is hardware. Fails with the system's code.
func encoderIsHardware(_ spec: ClipSpec) throws -> Bool {
    var created: VTCompressionSession?
    try check(VTCompressionSessionCreate(
        allocator: nil, width: Int32(spec.width), height: Int32(spec.height), codecType: spec.codecType,
        encoderSpecification: nil, imageBufferAttributes: nil, compressedDataAllocator: nil,
        outputCallback: nil, refcon: nil, compressionSessionOut: &created), "Kein Encoder")
    guard let session = created else { throw MeasureError("Kein Encoder") }
    defer { VTCompressionSessionInvalidate(session) }
    if let profile = spec.profile {
        try check(VTSessionSetProperty(
            session, key: kVTCompressionPropertyKey_ProfileLevel, value: profile as CFString),
            "Encoder ohne dieses Profil")
    }
    try check(VTCompressionSessionPrepareToEncodeFrames(session), "Encoder startet nicht")
    return try readFlag(session, kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder)
}

func readFlag(_ session: VTSession, _ key: CFString) throws -> Bool {
    var value: CFTypeRef?
    let status = withUnsafeMutablePointer(to: &value) {
        VTSessionCopyProperty(session, key: key, allocator: nil, valueOut: $0)
    }
    try check(status, "Hardware oder Software nicht erkennbar")
    return (value as? Bool) ?? false
}
