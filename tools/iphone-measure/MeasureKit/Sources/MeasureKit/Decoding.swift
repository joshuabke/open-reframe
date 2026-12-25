// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Synchronization
import VideoToolbox

/// Reads the pictures of a video in order.
final class FrameReader {
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private(set) var frames = 0

    /// Without a pixel format the decoder hands out what it likes best, without a size the pictures as they are.
    init(_ url: URL, format: OSType?, size: (width: Int, height: Int)? = nil) async throws {
        let (asset, track) = try await videoTrack(url)
        let reader = try AVAssetReader(asset: asset)
        var settings: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        if let format { settings[kCVPixelBufferPixelFormatTypeKey as String] = format }
        if let size {
            settings[kCVPixelBufferWidthKey as String] = size.width
            settings[kCVPixelBufferHeightKey as String] = size.height
        }
        output = try catchingException {
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else { throw MeasureError("AVAssetReader nimmt das Format nicht an") }
            reader.add(output)
            return output
        }
        self.reader = reader
        guard try catchingException({ reader.startReading() }) else {
            throw reader.error ?? MeasureError("Lesen beginnt nicht")
        }
    }

    /// The next picture, nil at the end of the video.
    func next() throws -> CVPixelBuffer? {
        while let sample = output.copyNextSampleBuffer() {
            guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            frames += 1
            return buffer
        }
        if reader.status != .completed {
            throw StoppedError(frames: frames, underlying: reader.error ?? MeasureError("Lesen abgebrochen"))
        }
        return nil
    }

    func cancel() { reader.cancelReading() }
}

/// The track does not keep its asset, so both are handed back.
func videoTrack(_ url: URL) async throws -> (AVURLAsset, AVAssetTrack) {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
        throw MeasureError("Keine Videospur")
    }
    return (asset, track)
}

public func clipFacts(_ url: URL) async throws -> ClipFacts {
    let (asset, track) = try await videoTrack(url)
    defer { withExtendedLifetime(asset) {} }
    guard let format = try await track.load(.formatDescriptions).first else {
        throw MeasureError("Videospur ohne Beschreibung")
    }
    return ClipFacts(format)
}

struct DecodeResult: Sendable {
    var frames: Int
    var seconds: Double
    var pixelFormat: OSType
    var width: Int
    var height: Int
    /// Whether the planes can be used as Metal textures without copying.
    var metal: String

    var perSecond: Double { Double(frames) / seconds }
}

/// Decodes a video and measures how fast that goes. `limit` stops early.
func decodeClip(
    _ url: URL, format: OSType?, limit: Int = .max, progress: @Sendable (Int) -> Void = { _ in }
) async throws -> DecodeResult {
    let drawing = try Drawing()
    let watch = Stopwatch()
    let reader = try await FrameReader(url, format: format)
    defer { reader.cancel() }
    var result: DecodeResult?
    while reader.frames < limit, try autoreleasepool(invoking: {
        guard let buffer = try reader.next() else { return false }
        if result == nil {
            result = DecodeResult(
                frames: 0, seconds: 0, pixelFormat: CVPixelBufferGetPixelFormatType(buffer),
                width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                metal: metalAnswer(buffer, drawing))
        }
        return true
    }) {
        try Task.checkCancellation()
        if reader.frames % 25 == 0 { progress(reader.frames) }
    }
    guard var result else { throw MeasureError("Kein einziges Bild") }
    result.frames = reader.frames
    result.seconds = watch.seconds
    return result
}

private func metalAnswer(_ buffer: CVPixelBuffer, _ drawing: Drawing) -> String {
    guard CVPixelBufferGetIOSurface(buffer) != nil else { return "nein, liegt nicht im gemeinsamen Speicher" }
    do { return "ja, Ebenen: \(try drawing.planes(of: buffer).textures.count)" }
    catch { return "nein, \(describe(error))" }
}

struct DecoderFacts: Sendable {
    /// Nil if the decoder does not say.
    var hardware: Bool?
    /// What the decoder hands out when nobody asks for anything.
    var pixelFormat: OSType
}

/// Asks VideoToolbox directly: hardware or not, and the decoder's own pixel format.
func decoderFacts(_ url: URL) async throws -> DecoderFacts {
    let (asset, track) = try await videoTrack(url)
    guard let format = try await track.load(.formatDescriptions).first else {
        throw MeasureError("Videospur ohne Beschreibung")
    }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output)
    guard reader.startReading() else { throw reader.error ?? MeasureError("Lesen beginnt nicht") }
    defer { reader.cancelReading() }

    var created: VTDecompressionSession?
    try check(VTDecompressionSessionCreate(
        allocator: nil, formatDescription: format, decoderSpecification: nil, imageBufferAttributes: nil,
        outputCallback: nil, decompressionSessionOut: &created), "Kein Decoder")
    guard let session = created else { throw MeasureError("Kein Decoder") }
    defer { VTDecompressionSessionInvalidate(session) }

    let found = Found()
    while found.isOpen, let sample = output.copyNextSampleBuffer() {
        guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
        try check(VTDecompressionSessionDecodeFrame(
            session, sampleBuffer: sample, flags: [], infoFlagsOut: nil
        ) { status, _, buffer, _, _ in
            found.set(status, buffer.map(CVPixelBufferGetPixelFormatType))
        }, "Dekodieren")
        VTDecompressionSessionWaitForAsynchronousFrames(session)
    }
    let (status, pixelFormat) = found.value
    try check(status, "Dekodieren")
    guard let pixelFormat else { throw MeasureError("Decoder gibt kein Bild heraus") }
    return DecoderFacts(
        hardware: try? readFlag(session, kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder),
        pixelFormat: pixelFormat)
}

/// The first answer of a decoder, handed over from its callback.
private final class Found: Sendable {
    private let state = Mutex<(OSStatus, OSType?)>((noErr, nil))
    var value: (OSStatus, OSType?) { state.withLock { $0 } }
    var isOpen: Bool { state.withLock { $0.0 == noErr && $0.1 == nil } }
    func set(_ status: OSStatus, _ format: OSType?) { state.withLock { $0 = (status, format ?? $0.1) } }
}
