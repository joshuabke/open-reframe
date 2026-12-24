// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import Testing

struct RangePickTests {
    let rate = FrameRate(30000, 1001)

    @Test func beginsWithTheFirstMinute() {
        #expect(RangePick(length: 100_000, rate: rate).range == 0 ..< 1798)
        #expect(RangePick(length: 500, rate: rate).range == 0 ..< 500)
    }

    @Test func keepsWhatWasPickedBefore() {
        #expect(RangePick(length: 100_000, rate: rate, range: 400 ..< 900).range == 400 ..< 900)
        #expect(RangePick(length: 1000, rate: rate, range: 400 ..< 9000).range == 400 ..< 1000)
        #expect(RangePick(length: 1000, rate: rate, range: 2000 ..< 9000).range == 0 ..< 1000)
    }

    @Test func edgesStayInTheSourceAndASecondApart() {
        var pick = RangePick(length: 10_000, rate: rate, range: 3000 ..< 6000)
        pick.move(.start, to: -50)
        #expect(pick.range == 0 ..< 6000)
        pick.move(.start, to: 7000)
        #expect(pick.range == 5970 ..< 6000)
        pick.move(.end, to: 20_000)
        #expect(pick.range == 5970 ..< 10_000)
        pick.move(.end, to: 0)
        #expect(pick.range == 5970 ..< 6000)
    }

    @Test func stepsBySeconds() {
        var pick = RangePick(length: 10_000, rate: rate, range: 3000 ..< 6000)
        pick.step(.start, seconds: 1)
        pick.step(.end, seconds: -10)
        #expect(pick.range == 3030 ..< 5700)
        pick.takeAll()
        pick.step(.end, seconds: 1)
        #expect(pick.range == 0 ..< 10_000)
    }

    /// Shorter than a second: nothing to pick, and no crash.
    @Test func aVeryShortSource() {
        var pick = RangePick(length: 5, rate: rate)
        pick.move(.start, to: 3)
        pick.move(.end, to: 1)
        #expect(pick.range == 0 ..< 5)
    }

    @Test func longIsMoreThanFiveMinutes() {
        #expect(!RangePick.isNeeded(length: 7500, rate: FrameRate(25)))
        #expect(RangePick.isNeeded(length: 7501, rate: FrameRate(25)))
    }
}
