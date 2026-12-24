// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Accelerate
import CoreVideo

/// How a stored picture has to be turned for display, as in `SourceFacts`: first the flip, then the clockwise turn.
struct PictureTurn: Equatable, Sendable {
    var rotation: Int
    var isMirrored: Bool

    init(_ facts: SourceFacts) { (rotation, isMirrored) = (facts.rotation, facts.isMirrored) }

    /// The same for Vision, which then gives places in the displayed picture.
    var orientation: CGImagePropertyOrientation {
        switch (rotation, isMirrored) {
        case (90, false): .right
        case (180, false): .down
        case (270, false): .left
        case (90, true): .rightMirrored
        case (180, true): .downMirrored
        case (270, true): .leftMirrored
        case (_, true): .upMirrored
        default: .up
        }
    }

    /// Where a displayed pixel is stored.
    /// - Parameter width: of the stored picture.
    func stored(_ x: Int, _ y: Int, width: Int, height: Int) -> (x: Int, y: Int) {
        var place = switch rotation {
        case 90: (x: y, y: height - 1 - x)
        case 180: (x: width - 1 - x, y: height - 1 - y)
        case 270: (x: width - 1 - y, y: x)
        default: (x: x, y: y)
        }
        if isMirrored { place.x = width - 1 - place.x }
        return place
    }
}

/// The brightness of a picture as displayed, small: enough to see what moves.
struct GrayPicture: @unchecked Sendable {
    /// Long side of `buffer`. `values` are half as large.
    static let longSide = 320

    /// For Vision. Nobody writes to it any more.
    let buffer: CVPixelBuffer
    let width: Int
    let height: Int
    let values: [Float]

    /// - Parameter picture: of the Proxy, 8 bit in planes.
    init(_ picture: CVPixelBuffer, turn: PictureTurn) throws {
        CVPixelBufferLockBaseAddress(picture, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
        let (wide, high) = (CVPixelBufferGetWidthOfPlane(picture, 0), CVPixelBufferGetHeightOfPlane(picture, 0))
        let scale = Double(Self.longSide) / Double(max(wide, high))
        let side = { (length: Int) in max(16, 2 * Int((Double(length) * scale / 2).rounded())) }
        let (storedWidth, storedHeight) = (side(wide), side(high))
        var source = vImage_Buffer(
            data: CVPixelBufferGetBaseAddressOfPlane(picture, 0), height: vImagePixelCount(high), width: vImagePixelCount(wide),
            rowBytes: CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
        )
        var error = vImage_Error(kvImageNoError)
        let stored = [UInt8](unsafeUninitializedCapacity: storedWidth * storedHeight) { cells, count in
            var target = vImage_Buffer(data: cells.baseAddress, height: vImagePixelCount(storedHeight), width: vImagePixelCount(storedWidth), rowBytes: storedWidth)
            error = vImageScale_Planar8(&source, &target, nil, vImage_Flags(kvImageDoNotTile))
            count = storedWidth * storedHeight
        }
        guard error == kvImageNoError else { throw CocoaError(.featureUnsupported) }

        let (shownWidth, shownHeight) = turn.rotation % 180 == 0 ? (storedWidth, storedHeight) : (storedHeight, storedWidth)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, shownWidth, shownHeight, kCVPixelFormatType_OneComponent8, [
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ] as CFDictionary, &made)
        guard let made else { throw CocoaError(.featureUnsupported) }
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        let (width, height) = (shownWidth / 2, shownHeight / 2)
        var values = [Float](repeating: 0, count: width * height)
        let (pixels, stride) = (CVPixelBufferGetBaseAddress(made)!.assumingMemoryBound(to: UInt8.self), CVPixelBufferGetBytesPerRow(made))
        stored.withUnsafeBufferPointer { stored in
            values.withUnsafeMutableBufferPointer { values in
                for y in 0 ..< shownHeight {
                    for x in 0 ..< shownWidth {
                        let place = turn.stored(x, y, width: storedWidth, height: storedHeight)
                        let value = stored[place.y * storedWidth + place.x]
                        pixels[y * stride + x] = value
                        values[y / 2 * width + x / 2] += Float(value) / 4
                    }
                }
            }
        }
        (buffer, self.width, self.height, self.values) = (made, width, height, values)
    }

    /// The value between the pixels, nil outside. Whole numbers are the centres of the pixels.
    func value(_ x: Double, _ y: Double) -> Float? {
        guard x >= 0, y >= 0, x <= Double(width - 1), y <= Double(height - 1) else { return nil }
        let (column, row) = (min(Int(x), width - 2), min(Int(y), height - 2))
        let (dx, dy) = (Float(x - Double(column)), Float(y - Double(row)))
        let place = row * width + column
        let (above, below) = (values[place] * (1 - dx) + values[place + 1] * dx, values[place + width] * (1 - dx) + values[place + width + 1] * dx)
        return above * (1 - dy) + below * dy
    }
}
