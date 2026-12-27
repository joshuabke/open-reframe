// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Accelerate
import CoreVideo
import ImageIO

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

    /// For Vision: only the contrast to the surroundings, limited, so that neither light nor something bright in front of
    /// the camera decides how two pictures lie on each other. Nobody writes to it any more.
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
        let made = try Self.empty(shownWidth, shownHeight)
        let pixels = try Self.lock(made, []).assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRow(made)
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        let (width, height) = (shownWidth / 2, shownHeight / 2)
        var values = [Float](repeating: 0, count: width * height)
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
        try Self.keepContrast(pixels, shownWidth, shownHeight, stride)
        (buffer, self.width, self.height, self.values) = (made, width, height, values)
    }

    private static func keepContrast(_ pixels: UnsafeMutablePointer<UInt8>, _ width: Int, _ height: Int, _ stride: Int) throws {
        var picture = vImage_Buffer(data: pixels, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: stride)
        var error = vImage_Error(kvImageNoError)
        let around = [UInt8](unsafeUninitializedCapacity: width * height) { cells, count in
            var target = vImage_Buffer(data: cells.baseAddress, height: picture.height, width: picture.width, rowBytes: width)
            error = vImageBoxConvolve_Planar8(&picture, &target, nil, 0, 0, 15, 15, 0, vImage_Flags(kvImageEdgeExtend))
            count = width * height
        }
        guard error == kvImageNoError else { throw CocoaError(.featureUnsupported) }
        for y in 0 ..< height {
            for x in 0 ..< width {
                let contrast = Int(pixels[y * stride + x]) - Int(around[y * width + x])
                pixels[y * stride + x] = UInt8(128 + min(max(5 * contrast, -100), 100))
            }
        }
    }

    /// A part of `buffer`, to be laid over another one.
    func part(_ origin: SIMD2<Int>, _ size: SIMD2<Int>) throws -> CVPixelBuffer {
        if origin == SIMD2(0, 0), size == SIMD2(CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer)) { return buffer }
        let part = try Self.empty(size.x, size.y)
        let from = try Self.lock(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let to = try Self.lock(part, [])
        defer { CVPixelBufferUnlockBaseAddress(part, []) }
        for row in 0 ..< size.y {
            memcpy(
                to + row * CVPixelBufferGetBytesPerRow(part),
                from + (origin.y + row) * CVPixelBufferGetBytesPerRow(buffer) + origin.x, size.x
            )
        }
        return part
    }

    /// Where the pixels of a picture without planes begin. To be unlocked afterwards. If the system has no room for it,
    /// Autoframe fails and can be tried again, and the app goes on.
    static func lock(_ picture: CVPixelBuffer, _ flags: CVPixelBufferLockFlags) throws -> UnsafeMutableRawPointer {
        let status = CVPixelBufferLockBaseAddress(picture, flags)
        guard status == kCVReturnSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        guard let pixels = CVPixelBufferGetBaseAddress(picture) else {
            CVPixelBufferUnlockBaseAddress(picture, flags)
            throw CocoaError(.featureUnsupported)
        }
        return pixels
    }

    private static func empty(_ width: Int, _ height: Int) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_OneComponent8, [
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ] as CFDictionary, &made)
        guard let made else { throw CocoaError(.featureUnsupported) }
        return made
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
