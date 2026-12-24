// Shotwise. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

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

    func newBuffer() throws -> CVPixelBuffer { try makeBuffer(pool) }

    /// Waits until the encoder takes the picture. Counted in waits, not in time: the app may be suspended meanwhile.
    func append(_ buffer: CVPixelBuffer, frame: Int) async throws {
        var waits = 0
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? MeasureError("Schreiben abgebrochen") }
            waits += 1
            if waits > 60_000 { throw MeasureError("Der Encoder nimmt seit einer Minute kein Bild mehr an") }
            try await Task.sleep(for: .milliseconds(1))
        }
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: ClipSpec.rate)) else {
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
    var buffer: CVPixelBuffer?
    try check(CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer), "Bildspeicher")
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
@discardableResult
func encodeClip(
    _ spec: ClipSpec, frames: Int, to url: URL, progress: @Sendable (Int) -> Void = { _ in }
) async throws -> EncodeResult {
    let drawing = try Drawing()
    let writer = try MovieWriter(spec, to: url)
    var drawingTime = 0.0
    let watch = Stopwatch()
    for frame in 0..<frames {
        do {
            try Task.checkCancellation()
            let buffer = try autoreleasepool {
                let buffer = try writer.newBuffer()
                let watch = Stopwatch()
                try drawing.drawTestPicture(frame, into: buffer)
                drawingTime += watch.seconds
                return buffer
            }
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
