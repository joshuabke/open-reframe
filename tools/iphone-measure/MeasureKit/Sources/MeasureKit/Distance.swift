// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Accelerate
import CoreVideo
import Foundation

/// The values of a picture, to keep it in a file and to compare another one with it.
struct PictureValues {
    /// Brightness, then colour. Counted in steps of 8 bit, also for 10.
    let planes: [[Float]]

    init(_ buffer: CVPixelBuffer) throws {
        let is8Bit = CVPixelBufferGetPixelFormatType(buffer) == planarFormat(bits: 8, chroma: .c420)
        try check(CVPixelBufferLockBaseAddress(buffer, .readOnly), "Bild lesen")
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        planes = (0..<2).map { plane in
            let samples = CVPixelBufferGetWidthOfPlane(buffer, plane) * (plane + 1), rows = CVPixelBufferGetHeightOfPlane(buffer, plane)
            let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane)!, rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            var values = [Float](repeating: 0, count: samples * rows)
            values.withUnsafeMutableBufferPointer { values in
                for row in 0..<rows {
                    let from = base + row * rowBytes, to = values.baseAddress! + row * samples
                    if is8Bit { vDSP_vfltu8(from.assumingMemoryBound(to: UInt8.self), 1, to, 1, vDSP_Length(samples)) } else {
                        vDSP_vfltu16(from.assumingMemoryBound(to: UInt16.self), 1, to, 1, vDSP_Length(samples))
                    }
                }
            }
            return is8Bit ? values : vDSP.divide(values, 256)
        }
    }

    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        // Two thirds of 4:2:0 are brightness.
        let values = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        planes = [Array(values[..<(values.count * 2 / 3)]), Array(values[(values.count * 2 / 3)...])]
    }

    func write(to url: URL) throws { try (planes[0] + planes[1]).withUnsafeBytes { try Data($0).write(to: url) } }

    func distance(to other: PictureValues) throws -> PictureDistance {
        var result = PictureDistance()
        for (plane, (mine, others)) in zip(planes, other.planes).enumerated() {
            guard mine.count == others.count else { throw MeasureError("Das Bild hat eine andere Größe als das Vergleichsbild") }
            let gaps = vDSP.subtract(mine, others)
            result.planes[plane] = (Double(vDSP.maximumMagnitude(gaps)), Double(vDSP.meanMagnitude(gaps)))
        }
        return result
    }
}

/// How far apart pictures are, in steps of 8 bit.
struct PictureDistance {
    var planes: [(largest: Double, mean: Double)] = [(0, 0), (0, 0)]

    /// The largest of all pictures and the mean of their means.
    init(of all: [PictureDistance] = []) {
        for plane in 0..<2 where !all.isEmpty {
            planes[plane] = (all.map(\.planes[plane].largest).max()!, all.map(\.planes[plane].mean).reduce(0, +) / Double(all.count))
        }
    }

    var text: String {
        zip(["Helligkeit", "Farbe"], planes).map { "\($0) größte \(number($1.largest, 2)), mittlere \(number($1.mean, 3))" }.joined(separator: "; ")
    }
}
