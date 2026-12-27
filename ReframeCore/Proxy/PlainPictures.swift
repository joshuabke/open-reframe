// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics
import CoreVideo
import VideoToolbox

/// The pictures of a Proxy in Rec.709 with 8 bit. Only the player shows a Proxy in HDR. The search for Cuts, Autoframe
/// and the pictures of the Shots look at these, so they find the same as in a Proxy that never was in HDR.
final class PlainPictures {
    private static let pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange

    /// Nil if the pictures are like that anyway.
    private let converting: (drawing: PictureDrawing, pool: CVPixelBufferPool)?

    /// - Parameter facts: of the Proxy.
    init(_ facts: SourceFacts) throws {
        guard facts.isHDR else {
            converting = nil
            return
        }
        var stored = facts
        (stored.rotation, stored.isMirrored) = (0, false)
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, Self.attributes(facts.width, facts.height), &pool)
        guard let pool else { throw CocoaError(.featureUnsupported) }
        converting = (try PictureDrawing(stored, to: Self.pixelFormat), pool)
    }

    /// The same picture, as large and stored in the same direction.
    func plain(_ picture: CVPixelBuffer) throws -> CVPixelBuffer {
        guard let (drawing, pool) = converting else { return picture }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let made else { throw CocoaError(.featureUnsupported) }
        try drawing.draw(picture, Crop(cx: 0.5, cy: 0.5, w: 1, h: 1), into: made)
        return made
    }

    /// A picture as it is displayed, for the interface. The system would do that too, but bend the highlights in its own way.
    /// - Parameter facts: of the Proxy, which is in HDR.
    static func image(of picture: CVPixelBuffer, _ facts: SourceFacts, longSide: Int) throws -> CGImage {
        let (width, height) = facts.rotation % 180 == 0 ? (facts.width, facts.height) : (facts.height, facts.width)
        let scale = min(1, Double(longSide) / Double(max(width, height)))
        let even = { (length: Int) in max(2, 2 * Int((Double(length) * scale / 2).rounded())) }
        var (made, image) = (CVPixelBuffer?.none, CGImage?.none)
        CVPixelBufferCreate(nil, even(width), even(height), pixelFormat, attributes(even(width), even(height)), &made)
        guard let made else { throw CocoaError(.featureUnsupported) }
        try PictureDrawing(facts, to: pixelFormat).draw(picture, Crop(cx: 0.5, cy: 0.5, w: 1, h: 1), into: made)
        VTCreateCGImageFromCVPixelBuffer(made, options: nil, imageOut: &image)
        guard let image else { throw CocoaError(.featureUnsupported) }
        return image
    }

    private static func attributes(_ width: Int, _ height: Int) -> CFDictionary {
        [
            kCVPixelBufferPixelFormatTypeKey: pixelFormat, kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
            kCVPixelBufferIOSurfacePropertiesKey: [String: Any](), kCVPixelBufferMetalCompatibilityKey: true,
        ] as CFDictionary
    }
}
