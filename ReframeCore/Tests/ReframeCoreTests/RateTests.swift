// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreMedia
import Testing
@testable import ReframeCore

struct RateTests {
    static let rates: [(Int64, Int64)] = FrameRate.standard.map { (Int64($0.numerator), Int64($0.denominator)) } + [(15, 1), (12, 1), (2997, 100)]

    /// The combinations of rate, time base and length, rounded and cut off, that docs/architecture.md speaks of.
    @Test func constantRatesHaveNoDoubleOrMissingFrame() throws {
        var tried = 0
        for (index, rate) in Self.rates.enumerated() {
            for timescale in [Int32(600), 1000, 24000, 30000, 90000] {
                for count in [20, 300, 20000] {
                    for half in [Int64(1), 0] {
                        let ticks = (0 ... Int64(count)).map { (2 * $0 * rate.1 * Int64(timescale) + half * rate.0) / (2 * rate.0) }
                        let timeline = try Timeline(ticks: ticks, timescale: timescale)
                        let name = "\(rate) in \(timescale), \(count) pictures, half \(half)"
                        #expect(timeline.isConstant, "\(name)")
                        #expect(timeline.length == count, "\(name)")
                        #expect((0 ..< timeline.length).allSatisfy { timeline.picture(at: $0) == $0 }, "\(name)")
                        if count >= 300, index < FrameRate.standard.count {
                            #expect(timeline.rate == FrameRate.standard[index], "\(name)")
                        }
                        tried += 1
                    }
                }
            }
        }
        #expect(tried == 450)
    }

    @Test func ownRatesStaySimple() throws {
        for rate in [(Int64(15), Int64(1)), (12, 1), (12000, 1001), (25, 2), (2997, 100)] {
            let ticks = (0 ... Int64(1000)).map { TestVideo.roundedTick($0, rate, 90000) }
            #expect(try Timeline(ticks: ticks, timescale: 90000).rate == FrameRate(Int32(rate.0), Int32(rate.1)))
        }
    }

    @Test func missingPicturesDoNotPullTheRate() throws {
        for rate in FrameRate.standard {
            let all = (0 ... Int64(5000)).map { TestVideo.roundedTick($0, (Int64(rate.numerator), Int64(rate.denominator)), 600) }
            let kept = (0 ... 5000).filter { $0 % 7 != 3 && !(200 ..< 230).contains($0) }
            let timeline = try Timeline(ticks: kept.map { all[$0] }, timescale: 600)
            #expect(timeline.rate == rate)
            #expect(timeline.isConstant)
            #expect(timeline.length == 5000)
            // In a gap the picture before it stays.
            #expect((0 ..< timeline.length).allSatisfy { frame in kept[timeline.picture(at: frame)] == kept.last { $0 <= frame } })
        }
    }

    /// 600 pictures with one gap in the middle, rounded and cut off.
    @Test func aLongGapDoesNotChangeTheRate() throws {
        var wrong: [String] = []
        for rate in FrameRate.standard {
            let exact = (Int64(rate.numerator), Int64(rate.denominator))
            for timescale in [Int32(600), 1000, 24000, 30000, 90000] {
                for gap in [Int64(1), 2, 5, 10, 30, 60, 200, 600, 1200, 20000] {
                    for half in [Int64(1), 0] {
                        let numbers = Array(0 ..< Int64(300)) + Array(300 + gap ... 600 + gap)
                        let ticks = numbers.map { (2 * $0 * exact.1 * Int64(timescale) + half * exact.0) / (2 * exact.0) }
                        let timeline = try Timeline(ticks: ticks, timescale: timescale)
                        if timeline.rate != rate || !timeline.isConstant || timeline.length != 600 + Int(gap) {
                            wrong.append("\(rate) in \(timescale), \(gap) missing, half \(half): \(timeline.rate) \(timeline.isConstant)")
                        }
                    }
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) wrong: \(wrong.prefix(10))")
    }

    @Test func variableRateGetsTheClosestStandardRate() throws {
        // 1/30 s and now and then 1/24 s.
        var ticks: [Int64] = [0]
        for number in 0 ..< 3000 { ticks.append(ticks.last! + (number % 10 == 9 ? 25 : 20)) }
        let timeline = try Timeline(ticks: ticks, timescale: 600)
        #expect(!timeline.isConstant)
        #expect(timeline.rate == FrameRate(30000, 1001))
    }

    @Test func aStoredRateIsKept() throws {
        let index = FrameIndex(timescale: 600, pictures: pictures((0 ... 100).map { $0 * 24 }), segments: [whole(2400, 600)])
        #expect(try Timeline(index: index, rate: FrameRate(50)).length == 200)
    }

    @Test func savedAsText() throws {
        let saved = try JSONEncoder().encode([FrameRate(30000, 1001), FrameRate(25)])
        #expect(String(decoding: saved, as: UTF8.self) == #"["30000\/1001","25"]"#)
        #expect(try JSONDecoder().decode([FrameRate].self, from: saved) == [FrameRate(30000, 1001), FrameRate(25)])
        for broken in ["0", "25/0", "-25", "x", "25/", "1/2/3", ""] {
            #expect(throws: DecodingError.self) { try JSONDecoder().decode([FrameRate].self, from: Data("[\"\(broken)\"]".utf8)) }
        }
    }
}

func pictures(_ ticks: [Int64]) -> [PictureSpan] { zip(ticks, ticks.dropFirst()).map { PictureSpan(start: $0, duration: $1 - $0) } }

func whole(_ end: Int64, _ timescale: Int32) -> CMTimeMapping {
    let range = CMTimeRange(start: .zero, duration: CMTime(value: end, timescale: timescale))
    return CMTimeMapping(source: range, target: range)
}

extension Timeline {
    /// - Parameter ticks: start of every picture and the end of the last one.
    init(ticks: [Int64], timescale: Int32) throws {
        try self.init(index: FrameIndex(timescale: timescale, pictures: ReframeCoreTests.pictures(ticks), segments: [whole(ticks.last!, timescale)]))
    }
}
