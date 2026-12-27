// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreVideo

/// What the values of a picture mean, in the words of the file. A log curve has no word for `transfer`, so it is nil.
struct ColorTags: Equatable, Sendable {
    var primaries: String?
    var transfer: String?
    var matrix: String?

    static let rec709 = ColorTags(
        primaries: kCVImageBufferColorPrimaries_ITU_R_709_2 as String,
        transfer: kCVImageBufferTransferFunction_ITU_R_709_2 as String,
        matrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String
    )

    var isHLG: Bool { transfer == kCVImageBufferTransferFunction_ITU_R_2100_HLG as String }
    var isPQ: Bool { transfer == kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String }
    var isHDR: Bool { isHLG || isPQ }

    /// Share of red and of blue in the brightness. HDR without a word about it is Rec.2020.
    var redAndBlue: (Double, Double) {
        if matrix == kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String { return (0.2126, 0.0722) }
        if matrix == kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String { return (0.299, 0.114) }
        return (0.2627, 0.0593)
    }

    /// Rows that turn linear light into the primaries of Rec.709.
    var toRec709: [SIMD4<Float>] {
        if primaries == kCVImageBufferColorPrimaries_ITU_R_709_2 as String {
            return [SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0)]
        }
        if primaries == kCVImageBufferColorPrimaries_P3_D65 as String {
            return [SIMD4(1.224940, -0.224940, 0, 0), SIMD4(-0.042057, 1.042057, 0, 0), SIMD4(-0.019638, -0.078636, 1.098274, 0)]
        }
        return [SIMD4(1.660491, -0.587641, -0.072850, 0), SIMD4(-0.124550, 1.132900, -0.008350, 0), SIMD4(-0.018151, -0.100579, 1.118730, 0)]
    }

    /// For a picture on the screen. Where the file says nothing or has a log curve, it is Rec.709, as in players. HDR
    /// without its primaries or its matrix is Rec.2020.
    var colorSpace: CGColorSpace {
        if isHDR, primaries == nil || matrix == nil {
            return ColorTags(
                primaries: primaries ?? kCVImageBufferColorPrimaries_ITU_R_2020 as String, transfer: transfer,
                matrix: matrix ?? kCVImageBufferYCbCrMatrix_ITU_R_2020 as String
            ).colorSpace
        }
        var attachments: [CFString: CFString] = [:]
        attachments[kCVImageBufferColorPrimariesKey] = primaries as CFString?
        attachments[kCVImageBufferTransferFunctionKey] = transfer as CFString?
        attachments[kCVImageBufferYCbCrMatrixKey] = matrix as CFString?
        return CVImageBufferCreateColorSpaceFromAttachments(attachments as CFDictionary)?.takeRetainedValue()
            ?? CGColorSpace(name: CGColorSpace.itur_709) ?? CGColorSpaceCreateDeviceRGB()
    }

    /// Writes the tags on a picture and removes all others.
    func mark(_ buffer: CVPixelBuffer) {
        CVBufferRemoveAllAttachments(buffer)
        for (key, value) in [
            (kCVImageBufferColorPrimariesKey, primaries), (kCVImageBufferTransferFunctionKey, transfer),
            (kCVImageBufferYCbCrMatrixKey, matrix),
        ] {
            if let value { CVBufferSetAttachment(buffer, key, value as CFString, .shouldPropagate) }
        }
    }
}

extension SourceFacts {
    var colorTags: ColorTags {
        ColorTags(primaries: colorPrimaries, transfer: transferFunction, matrix: yCbCrMatrix)
    }

    /// HLG or PQ.
    public var isHDR: Bool { colorTags.isHDR }

    /// HDR needs 10 bit. What is drawn in fewer becomes Rec.709, and nothing but this decides that.
    func becomesRec709(in depth: Int) -> Bool { isHDR && depth < 10 }

    /// Whether a film in this codec is still in HDR. Never if the Source is not.
    public func staysHDR(in codec: Export.Codec) -> Bool { isHDR && !becomesRec709(in: codec.depth) }
}
