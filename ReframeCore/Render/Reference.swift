// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreVideo

/// For measuring only: a picture as the app draws it, to compare other ways with.
@_spi(Measuring) public final class ReferenceDrawing {
    private let drawing: PictureDrawing

    /// - Parameter isQuick: as for the Proxy, see `PictureDrawing`.
    public init(_ facts: SourceFacts, to pixelFormat: OSType, isQuick: Bool) throws {
        drawing = try PictureDrawing(facts, to: pixelFormat, isQuick: isQuick)
    }

    public func draw(_ picture: CVPixelBuffer, _ crop: Crop, into result: CVPixelBuffer) throws { try drawing.draw(picture, crop, into: result) }
}

/// For measuring only: the weights of the drawing routine for one side of a picture, see `Resampling`.
@_spi(Measuring) public struct FilterWeights: Sendable {
    public let first: [Int32]
    public let weights: [Float]
    public let taps: Int
    /// The stored samples that are read at all.
    public let used: Range<Int>

    /// - Parameter origin: where the first new sample lies, in stored samples. 0 is the centre of the first one.
    public init(origin: Double, step: Double, count: Int, samples: Int) {
        let resampling = Resampling(Resampling.Grid(origin: origin, step: step, count: count), samples: samples)
        (first, weights, taps, used) = (resampling.first, resampling.weights, resampling.taps, resampling.used)
    }
}
