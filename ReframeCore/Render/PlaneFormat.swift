// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreVideo
import Metal

/// How a pixel buffer in two planes stores its values: brightness in the first, Cb and Cr in the second.
struct PlaneFormat: Equatable, Sendable {
    /// Bits a code has. More than 8 stand in the upper part of 16.
    let depth: Int
    let isFullRange: Bool
    /// Pixels of the picture for one colour sample.
    let across: Int
    let down: Int

    /// All that `SourceFacts.pixelFormat` may ask the decoder for, and nothing else.
    init?(_ pixelFormat: OSType) {
        switch pixelFormat {
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange: self.init(8, false, 2, 2)
        case kCVPixelFormatType_420YpCbCr8BiPlanarFullRange: self.init(8, true, 2, 2)
        case kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange: self.init(8, false, 2, 1)
        case kCVPixelFormatType_422YpCbCr8BiPlanarFullRange: self.init(8, true, 2, 1)
        case kCVPixelFormatType_444YpCbCr8BiPlanarVideoRange: self.init(8, false, 1, 1)
        case kCVPixelFormatType_444YpCbCr8BiPlanarFullRange: self.init(8, true, 1, 1)
        case kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange: self.init(10, false, 2, 2)
        case kCVPixelFormatType_420YpCbCr10BiPlanarFullRange: self.init(10, true, 2, 2)
        case kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange: self.init(10, false, 2, 1)
        case kCVPixelFormatType_422YpCbCr10BiPlanarFullRange: self.init(10, true, 2, 1)
        case kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange: self.init(10, false, 1, 1)
        case kCVPixelFormatType_444YpCbCr10BiPlanarFullRange: self.init(10, true, 1, 1)
        case kCVPixelFormatType_422YpCbCr16BiPlanarVideoRange: self.init(16, false, 2, 1)
        case kCVPixelFormatType_444YpCbCr16BiPlanarVideoRange: self.init(16, false, 1, 1)
        default: return nil
        }
    }

    private init(_ depth: Int, _ isFullRange: Bool, _ across: Int, _ down: Int) {
        (self.depth, self.isFullRange, self.across, self.down) = (depth, isFullRange, across, down)
    }

    var textures: [MTLPixelFormat] { depth == 8 ? [.r8Unorm, .rg8Unorm] : [.r16Unorm, .rg16Unorm] }

    var highestCode: Double { Double(1 << depth - 1) }

    /// What a texture gives for the code 1.
    var unit: Double { depth == 8 ? 1 / 255 : Double(1 << (16 - depth)) / 65535 }

    /// The code of black or of no colour, and the distance in codes from black to white or from one end of a colour
    /// to the other.
    func levels(of plane: Int) -> (zero: Double, span: Double) {
        let step = Double(1 << (depth - 8))
        return switch (plane, isFullRange) {
        case (0, false): (16 * step, 219 * step)
        case (0, true): (0, highestCode)
        case (_, false): (128 * step, 224 * step)
        case (_, true): (128 * step, highestCode)
        }
    }

    /// Where the samples of a plane lie, in pixels from the left and the upper edge of the picture.
    /// - Parameter location: of the colour, as the file names it. Without one it is "Left", the rule of H.264 and HEVC.
    func samples(of plane: Int, location: String?) -> (across: Samples, down: Samples) {
        guard plane > 0 else { return (Samples(), Samples()) }
        let isOne = { (names: CFString...) in names.contains { $0 as String == location } }
        let isLeft = !isOne(kCVImageBufferChromaLocation_Center, kCVImageBufferChromaLocation_Top, kCVImageBufferChromaLocation_Bottom)
        let isTop = isOne(kCVImageBufferChromaLocation_TopLeft, kCVImageBufferChromaLocation_Top)
        let isBottom = isOne(kCVImageBufferChromaLocation_BottomLeft, kCVImageBufferChromaLocation_Bottom)
        let row = isTop ? 0.5 : isBottom ? 1.5 : 1
        return (
            across == 1 ? Samples() : Samples(first: isLeft ? 0.5 : 1, spacing: 2),
            down == 1 ? Samples() : Samples(first: row, spacing: 2)
        )
    }

    /// Along one side: the centre of the first sample and the distance to the next, in pixels.
    struct Samples: Equatable, Sendable {
        var first = 0.5
        var spacing = 1.0
    }
}
