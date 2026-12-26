// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Accelerate
import CoreVideo
@_spi(Measuring) import ReframeCore
import simd
import VideoToolbox

/// A way to draw a Crop of a decoded picture without Metal. Takes 4:2:0 with 10 bit and fills 4:2:0 with 8 or 10.
protocol PictureScaler: AnyObject {
    func draw(_ picture: CVPixelBuffer, _ crop: Crop, into result: CVPixelBuffer) throws
}

let wholePicture = Crop(cx: 0.5, cy: 0.5, w: 1, h: 1)

/// The Metal routine of the app, which the others are compared with.
final class MetalScaler: PictureScaler {
    private let drawing: ReferenceDrawing
    init(_ facts: SourceFacts, to pixelFormat: OSType, isQuick: Bool) throws {
        drawing = try ReferenceDrawing(facts, to: pixelFormat, isQuick: isQuick)
    }
    func draw(_ picture: CVPixelBuffer, _ crop: Crop, into result: CVPixelBuffer) throws { try drawing.draw(picture, crop, into: result) }
}

/// VideoToolbox. What does the work, a part of the chip made for it, the GPU or the CPU, is up to the system.
final class TransferScaler: PictureScaler {
    private let session: VTPixelTransferSession

    init() throws {
        var created: VTPixelTransferSession?
        try check(VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &created), "VTPixelTransferSession")
        guard let created else { throw MeasureError("VTPixelTransferSession fehlt") }
        session = created
        try check(VTSessionSetProperty(
            session, key: kVTPixelTransferPropertyKey_ScalingMode, value: kVTScalingMode_CropSourceToCleanAperture), "Ausschnitt mit VideoToolbox")
    }

    deinit { VTPixelTransferSessionInvalidate(session) }

    func draw(_ picture: CVPixelBuffer, _ crop: Crop, into result: CVPixelBuffer) throws {
        let (width, height) = (Double(CVPixelBufferGetWidth(picture)), Double(CVPixelBufferGetHeight(picture)))
        let aperture: [CFString: Double] = [
            kCVImageBufferCleanApertureWidthKey: crop.w * width, kCVImageBufferCleanApertureHeightKey: crop.h * height,
            kCVImageBufferCleanApertureHorizontalOffsetKey: (crop.cx - 0.5) * width,
            kCVImageBufferCleanApertureVerticalOffsetKey: (crop.cy - 0.5) * height,
        ]
        CVBufferSetAttachment(picture, kCVImageBufferCleanApertureKey, aperture as CFDictionary, .shouldNotPropagate)
        try check(VTPixelTransferSessionTransferImage(session, from: picture, to: result), "VTPixelTransferSessionTransferImage")
    }
}

/// Scaling with vImage, for whole pictures only.
final class VImageScaler: PictureScaler {
    /// The scaled planes in 16 bit, and room for vImage. Kept from picture to picture.
    private var planes: [vImage_Buffer] = []
    private var room: UnsafeMutableRawPointer?

    deinit {
        planes.forEach { $0.data.deallocate() }
        room?.deallocate()
    }

    func draw(_ picture: CVPixelBuffer, _ crop: Crop, into result: CVPixelBuffer) throws {
        guard crop == wholePicture else { throw MeasureError("vImageScale kennt keine Ausschnitte") }
        try withPlanes(picture, result) { stored, new, plane in
            var source = stored
            if planes.count == plane {
                let rowBytes = (Int(new.width) * 2 * (plane + 1) + 63) / 64 * 64
                let data = UnsafeMutableRawPointer.allocate(byteCount: rowBytes * Int(new.height), alignment: 64)
                planes.append(vImage_Buffer(data: data, height: new.height, width: new.width, rowBytes: rowBytes))
            }
            let scale = plane == 0 ? vImageScale_Planar16U : vImageScale_CbCr16U
            if room == nil {
                let size = scale(&source, &planes[plane], nil, vImage_Flags(kvImageGetTempBufferSize))
                if size > 0 { room = .allocate(byteCount: size, alignment: 64) }
            }
            // The planes of colour are smaller, so the room for brightness is enough for them.
            let error = scale(&source, &planes[plane], room, vImage_Flags(kvImageNoFlags))
            guard error == kvImageNoError else { throw MeasureError("vImageScale", status: OSStatus(error)) }
            nonisolated(unsafe) let scaled = planes[plane], new = new
            let samples = Int(new.width) * (plane + 1), store = Store(result)
            inBands(Int(new.height)) { rows in
                withUnsafeTemporaryAllocation(of: Float.self, capacity: samples) { line in
                    for row in rows {
                        let from = (scaled.data + row * scaled.rowBytes).assumingMemoryBound(to: UInt16.self)
                        vDSP_vfltu16(from, 1, line.baseAddress!, 1, vDSP_Length(samples))
                        store(line.baseAddress!, samples, to: new.data + row * new.rowBytes)
                    }
                }
            }
        }
    }
}

/// The sums of the Metal routine on the CPU: the same weights, and every sample is read. Only for pictures that are not
/// turned, with the colour on the left, like the test videos.
final class ProcessorScaler: PictureScaler {
    private struct Side: Hashable {
        var origin: Double, step: Double, count: Int, samples: Int
    }

    /// The weights of the last picture: a still Crop needs them again.
    private var kept: [Int: (side: Side, weights: FilterWeights)] = [:]

    private func weights(_ place: Int, _ side: Side) -> FilterWeights {
        if let last = kept[place], last.side == side { return last.weights }
        let new = FilterWeights(origin: side.origin, step: side.step, count: side.count, samples: side.samples)
        kept[place] = (side, new)
        return new
    }

    func draw(_ picture: CVPixelBuffer, _ crop: Crop, into result: CVPixelBuffer) throws {
        let store = Store(result)
        try withPlanes(picture, result) { stored, new, plane in
            // As in PictureDrawing: where the first sample lies and how far the next one is, in pixels.
            let spacing = plane == 0 ? 1.0 : 2, across = 0.5, down = plane == 0 ? 0.5 : 1
            let side = { (start: Double, length: Double, first: Double, count: vImagePixelCount, samples: vImagePixelCount) in
                let scale = length * Double(samples) / Double(count)
                let origin = (start * Double(samples) * spacing + first * scale - first) / spacing
                return Side(origin: origin, step: scale, count: Int(count), samples: Int(samples))
            }
            let columns = weights(2 * plane, side(crop.cx - crop.w / 2, crop.w, across, new.width, stored.width))
            let rows = weights(2 * plane + 1, side(crop.cy - crop.h / 2, crop.h, down, new.height, stored.height))
            scale(stored, new, channels: plane + 1, columns, rows, store)
        }
    }

    /// Columns first, one row of the result at a time, so nothing larger than a few rows is kept in between.
    private func scale(
        _ stored: vImage_Buffer, _ new: vImage_Buffer, channels: Int, _ columns: FilterWeights, _ rows: FilterWeights, _ store: Store
    ) {
        nonisolated(unsafe) let stored = stored, new = new
        let samples = columns.used.count * channels, count = columns.first.count
        // Whole vectors: the row is read a little beyond its end, and a weight there is 0.
        let length = (samples + 7) / 8 * 8 + 32
        let groups = (columns.taps + 3) / 4
        var padded = [Float](repeating: 0, count: count * groups * 4)
        for index in 0..<count {
            for tap in 0..<columns.taps { padded[index * groups * 4 + tap] = columns.weights[index * columns.taps + tap] }
        }
        let starts = columns.first.map { (Int($0) - columns.used.lowerBound) * channels }
        let across = padded

        inBands(rows.first.count) { band in
            // The last rows as numbers, each at its place modulo `taps`.
            withUnsafeTemporaryAllocation(of: Float.self, capacity: (rows.taps + 1) * length + count * channels) { room in
                room.initialize(repeating: 0)
                let recent = room.baseAddress!, line = recent + rows.taps * length, result = line + length
                var held = [Int](repeating: -1, count: rows.taps)
                rows.weights.withUnsafeBufferPointer { down in
                    for row in band {
                        let first = Int(rows.first[row])
                        for sample in first..<first + rows.taps where held[sample % rows.taps] != sample {
                            let from = (stored.data + sample * stored.rowBytes).assumingMemoryBound(to: UInt16.self)
                            vDSP_vfltu16(from + columns.used.lowerBound * channels, 1, recent + sample % rows.taps * length, 1, vDSP_Length(samples))
                            held[sample % rows.taps] = sample
                        }
                        let own = down.baseAddress! + row * rows.taps
                        for x in stride(from: 0, to: samples, by: 8) {
                            var sum = simd_float8()
                            for tap in 0..<rows.taps {
                                let value = UnsafeRawPointer(recent + (first + tap) % rows.taps * length + x).loadUnaligned(as: simd_float8.self)
                                sum = simd_muladd(value, simd_float8(repeating: own[tap]), sum)
                            }
                            UnsafeMutableRawPointer(line + x).storeBytes(of: sum, as: simd_float8.self)
                        }
                        if channels == 1 { Self.sumUp(line, starts, across, groups, into: result) } else { Self.sumUpPairs(line, starts, across, groups, into: result) }
                        store(result, count * channels, to: new.data + row * new.rowBytes)
                    }
                }
            }
        }
    }

    private static func sumUp(_ line: UnsafePointer<Float>, _ starts: [Int], _ weights: [Float], _ groups: Int, into result: UnsafeMutablePointer<Float>) {
        weights.withUnsafeBytes { weights in
            for index in starts.indices {
                var sum = simd_float4()
                for group in 0..<groups {
                    let value = UnsafeRawPointer(line + starts[index] + 4 * group).loadUnaligned(as: simd_float4.self)
                    sum = simd_muladd(value, weights.loadUnaligned(fromByteOffset: 16 * (index * groups + group), as: simd_float4.self), sum)
                }
                result[index] = simd_reduce_add(sum)
            }
        }
    }

    /// Cb and Cr stand side by side.
    private static func sumUpPairs(_ line: UnsafePointer<Float>, _ starts: [Int], _ weights: [Float], _ groups: Int, into result: UnsafeMutablePointer<Float>) {
        weights.withUnsafeBytes { weights in
            for index in starts.indices {
                var blue = simd_float4(), red = simd_float4()
                for group in 0..<groups {
                    let pairs = UnsafeRawPointer(line + starts[index] + 8 * group).loadUnaligned(as: simd_float8.self)
                    let weight = weights.loadUnaligned(fromByteOffset: 16 * (index * groups + group), as: simd_float4.self)
                    blue = simd_muladd(pairs.evenHalf, weight, blue)
                    red = simd_muladd(pairs.oddHalf, weight, red)
                }
                result[2 * index] = simd_reduce_add(blue)
                result[2 * index + 1] = simd_reduce_add(red)
            }
        }
    }
}

/// Rounds a row of 10 bit values, which stand in the upper part of 16, to the depth of the result.
private struct Store {
    private let is8Bit: Bool

    init(_ result: CVPixelBuffer) { is8Bit = CVPixelBufferGetPixelFormatType(result) == planarFormat(bits: 8, chroma: .c420) }

    /// - Parameter row: is changed on the way.
    func callAsFunction(_ row: UnsafeMutablePointer<Float>, _ count: Int, to result: UnsafeMutableRawPointer) {
        var toCode: Float = is8Bit ? 1 / 256 : 1 / 64, lowest: Float = 0, highest: Float = is8Bit ? 255 : 1023, length = Int32(count)
        let samples = vDSP_Length(count)
        vDSP_vsmul(row, 1, &toCode, row, 1, samples)
        vDSP_vclip(row, 1, &lowest, &highest, row, 1, samples)
        vvnintf(row, row, &length)
        if is8Bit { vDSP_vfixu8(row, 1, result.assumingMemoryBound(to: UInt8.self), 1, samples) } else {
            var up: Float = 64
            vDSP_vsmul(row, 1, &up, row, 1, samples)
            vDSP_vfixu16(row, 1, result.assumingMemoryBound(to: UInt16.self), 1, samples)
        }
    }
}

/// Shares rows between the cores. More bands than cores, because some cores are slower.
private func inBands(_ rows: Int, _ body: @Sendable (Range<Int>) -> Void) {
    let bands = min(16, rows)
    DispatchQueue.concurrentPerform(iterations: bands) { body(rows * $0 / bands..<rows * ($0 + 1) / bands) }
}

/// Both planes of a decoded picture and of the result, with their numbers.
private func withPlanes(
    _ picture: CVPixelBuffer, _ result: CVPixelBuffer, _ body: (_ stored: vImage_Buffer, _ new: vImage_Buffer, _ plane: Int) throws -> Void
) throws {
    let formats = [8, 10].map { planarFormat(bits: $0, chroma: .c420) }
    guard CVPixelBufferGetPixelFormatType(picture) == formats[1], formats.contains(CVPixelBufferGetPixelFormatType(result)) else {
        throw MeasureError("\(fourCC(CVPixelBufferGetPixelFormatType(picture))) nach \(fourCC(CVPixelBufferGetPixelFormatType(result))) ist nicht vorgesehen")
    }
    try check(CVPixelBufferLockBaseAddress(picture, .readOnly), "Bild lesen")
    defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
    try check(CVPixelBufferLockBaseAddress(result, []), "Bild schreiben")
    defer { CVPixelBufferUnlockBaseAddress(result, []) }
    let plane = { (buffer: CVPixelBuffer, plane: Int) in
        vImage_Buffer(
            data: CVPixelBufferGetBaseAddressOfPlane(buffer, plane), height: vImagePixelCount(CVPixelBufferGetHeightOfPlane(buffer, plane)),
            width: vImagePixelCount(CVPixelBufferGetWidthOfPlane(buffer, plane)), rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, plane))
    }
    for index in 0..<2 { try body(plane(picture, index), plane(result, index), index) }
    // The encoder takes the colours from the picture.
    CVBufferPropagateAttachments(picture, result)
}
