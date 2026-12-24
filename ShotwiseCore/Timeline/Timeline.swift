// Shotwise. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreMedia

/// The one constant frame rate of a Source and the picture that belongs to each frame.
/// The rules are in "One Timeline" in docs/architecture.md.
public struct Timeline: Sendable {
    public let rate: FrameRate
    /// False if the Source has a variable rate: a picture may then be shown twice or skipped.
    public let isConstant: Bool
    /// Number of frames, at least 1.
    public let length: Int
    /// Where frame 0 lies in the times of the asset. Negative if the edit list cuts into the first picture.
    public let zero: CMTime
    /// Where the first picture comes into view. After `zero` if the edit list cuts into it.
    let begin: CMTime

    /// The pictures as they are shown, in ticks from `zero`.
    let pictures: [PictureSpan]
    let timescale: Int32

    /// - Parameter rate: the rate stored with the Project. Without it the rate is chosen.
    init(index: FrameIndex, rate: FrameRate? = nil) throws {
        let scale = index.timescale
        var shown: [PictureSpan] = []
        var used: [Int64] = []
        var (zero, begin) = (CMTime.zero, CMTime.zero)

        for segment in index.segments {
            let (source, target) = (segment.source, segment.target)
            // Movie and media count in different time bases, so equal durations may differ by a rounded tick.
            let tick = CMTime(value: 1, timescale: max(100, min(source.duration.timescale, target.duration.timescale)))
            guard CMTimeAbsoluteValue(source.duration - target.duration) <= tick else { throw SourceError.changedSpeed }

            let (from, to) = (source.start.ticks(scale, .down), source.end.ticks(scale, .up))
            let next = index.pictures.partitioningIndex { $0.start > from }
            for picture in index.pictures[max(0, next - 1)...] {
                guard picture.start < to else { break }
                guard picture.end > from else { continue }
                used.append(picture.start)
                if shown.isEmpty {
                    // The first picture counts from its own start, even if only its end is shown.
                    zero = target.start - source.start + CMTime(value: picture.start, timescale: scale)
                    begin = CMTimeMaximum(zero, target.start)
                    let end = min(picture.duration, (target.end - zero).ticks(scale, .nearest))
                    shown.append(PictureSpan(start: 0, duration: max(1, end)))
                    continue
                }
                let shift = (target.start - source.start - zero).ticks(scale, .nearest)
                let start = max(picture.start + shift, (target.start - zero).ticks(scale, .nearest))
                let end = min(picture.end + shift, (target.end - zero).ticks(scale, .nearest))
                if end > start { shown.append(PictureSpan(start: start, duration: end - start)) }
            }
        }
        guard let last = shown.last else { throw SourceError.noPictures }

        // The rate is a property of the media. Cuts in the edit list must not bend the line.
        if index.segments.count > 1 {
            used.sort()
            used = used.enumerated().filter { $0.offset == 0 || used[$0.offset - 1] != $0.element }.map(\.element)
        }
        let choice = RateChoice(starts: used, single: shown[0].duration, timescale: scale)

        self.rate = rate ?? choice.rate
        self.isConstant = choice.isConstant
        self.zero = zero
        self.begin = begin
        self.pictures = shown
        self.timescale = scale
        let (perTick, perFrame) = (Int128(self.rate.numerator), Int128(scale) * Int128(self.rate.denominator))
        length = max(1, Int(floorDivide(2 * Int128(last.end) * perTick + perFrame, 2 * perFrame)))
    }

    /// Index of the picture that frame `frame` shows: the last one that starts before `frame` + ½, counted in frames.
    func picture(at frame: Int) -> Int {
        guard frame > 0 else { return 0 }
        // start * rate < (frame + ½) * timescale, solved for the start.
        let (perTick, perFrame) = (Int128(rate.numerator), Int128(timescale) * Int128(rate.denominator))
        let limit = -floorDivide(-(2 * Int128(frame) + 1) * perFrame, 2 * perTick)
        return max(0, pictures.partitioningIndex { Int128($0.start) >= limit } - 1)
    }

    /// Where a frame starts in the times of the asset. Sound and player are addressed with it.
    public func time(of frame: Int) -> CMTime {
        zero + CMTime(value: Int64(frame) * Int64(rate.denominator), timescale: rate.numerator)
    }
}

extension RandomAccessCollection {
    /// First index whose element passes, if all elements that pass come last.
    func partitioningIndex(where passes: (Element) -> Bool) -> Index {
        var (low, high) = (startIndex, endIndex)
        while low < high {
            let middle = index(low, offsetBy: distance(from: low, to: high) / 2)
            if passes(self[middle]) { high = middle } else { low = index(after: middle) }
        }
        return low
    }
}
