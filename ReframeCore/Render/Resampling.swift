// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// One side of a picture on its way from the stored samples to those of the result: which samples each new one is made
/// of, and how much each counts. Worked out in double precision here, so the GPU only multiplies and adds, and a Crop
/// may lie anywhere between two pixels.
struct Resampling: Equatable, Sendable {
    /// Where the samples of the result lie, counted in stored samples: 0 is the centre of the first one. The step is
    /// negative if the picture is turned or flipped.
    struct Grid: Hashable, Sendable {
        var origin: Double
        var step: Double
        var count: Int
    }

    /// First stored sample for each new one. All that follow are inside the picture too.
    let first: [Int32]
    /// `taps` weights for each new sample. Their sum is 1.
    let weights: [Float]
    let taps: Int

    init(_ grid: Grid, samples: Int) {
        // When the picture shrinks the filter gets wider, or fine detail would flicker.
        let width = max(1, abs(grid.step))
        let reach = 3 * width
        let wide = Int((2 * reach).rounded(.up))
        let taps = min(wide, samples)
        var first = [Int32](), weights = [Float]()
        first.reserveCapacity(grid.count)
        weights.reserveCapacity(grid.count * taps)
        var own = [Double](repeating: 0, count: taps)
        for index in 0 ..< grid.count {
            let position = grid.origin + Double(index) * grid.step
            let start = Int((position - reach).rounded(.down)) + 1
            let begin = min(max(start, 0), samples - taps)
            for tap in own.indices { own[tap] = 0 }
            var sum = 0.0
            for sample in start ..< start + wide {
                let weight = Self.spline36((Double(sample) - position) / width)
                // Beyond the edge the last sample goes on.
                own[min(max(sample, 0), samples - 1) - begin] += weight
                sum += weight
            }
            first.append(Int32(begin))
            for weight in own { weights.append(Float(weight / sum)) }
        }
        (self.first, self.weights, self.taps) = (first, weights, taps)
    }

    /// The stored samples that are read at all.
    var used: Range<Int> { Int(first.min() ?? 0) ..< Int(first.max() ?? 0) + taps }

    /// Smooth over three samples to each side. The prototype used it as well.
    static func spline36(_ x: Double) -> Double {
        let x = abs(x)
        if x < 1 { return ((13 / 11 * x - 453 / 209) * x - 3 / 209) * x + 1 }
        if x < 2 { return ((-6 / 11 * (x - 1) + 270 / 209) * (x - 1) - 156 / 209) * (x - 1) }
        if x < 3 { return ((1 / 11 * (x - 2) - 45 / 209) * (x - 2) + 26 / 209) * (x - 2) }
        return 0
    }
}
