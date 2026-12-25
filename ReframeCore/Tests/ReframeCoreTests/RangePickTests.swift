// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
@testable import ReframeCore
import Testing

struct RangePickTests {
    let rate = FrameRate(30000, 1001)

    @Test func beginsWithEverythingOrTheFirstMinuteOfALongSource() {
        #expect(RangePick(length: 100_000, rate: rate).range == 0 ..< 1798)
        #expect(RangePick(length: 500, rate: rate).range == 0 ..< 500)
        // Five minutes are 8991.01 frames.
        #expect(RangePick(length: 8991, rate: rate).isWhole && !RangePick(length: 8991, rate: rate).isLong)
        #expect(RangePick(length: 8992, rate: rate).range == 0 ..< 1798 && RangePick(length: 8992, rate: rate).isLong)
        #expect(!RangePick(length: 7500, rate: FrameRate(25)).isLong && RangePick(length: 7501, rate: FrameRate(25)).isLong)
    }

    /// After a search that was broken off, the part from before is still selected, also if that is the whole of a long one.
    @Test(arguments: [0 ..< 20000, 300 ..< 900]) func aProjectKeepsItsRange(_ range: Range<Int>) {
        var project = Project.sample(length: 20000)
        #expect(RangePick(project).range == 0 ..< 1500)
        project.startSearch(in: range)
        #expect(RangePick(project).range == range)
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

    /// The screen says a second for the shortest part and a minute for the first one, whatever the rate.
    @Test(arguments: FrameRate.standard + [FrameRate(72, 5), FrameRate(5)]) func timesInWords(_ rate: FrameRate) {
        var pick = RangePick(length: rate.frames(in: 600), rate: rate)
        #expect(rate.wholeSeconds(of: pick.range.count) == 60)
        pick.step(.start, seconds: 1)
        #expect(rate.wholeSeconds(of: pick.range.lowerBound) == 1)
        pick.move(.end, to: 0)
        #expect(rate.wholeSeconds(of: pick.range.count) == 1)
    }

    /// Up to a second: nothing to pick, and no crash.
    @Test(arguments: [1, 5, 30]) func aVeryShortSource(_ length: Int) {
        var pick = RangePick(length: length, rate: rate)
        #expect(!pick.canBeShorter)
        pick.move(.start, to: 3)
        pick.move(.end, to: 1)
        pick.step(.end, seconds: -1)
        #expect(pick.range == 0 ..< length)
        #expect(RangePick(length: 31, rate: rate).canBeShorter)
    }
}

extension FrameSourceTests {
    /// The shortest there is goes all the way: search, player and film. The last one is a second of a longer Source.
    @Test(.needs(.h264), .needs(.metal), arguments: [(1, 0 ..< 1), (2, 0 ..< 2), (40, 15 ..< 40)]) func theShortestParts(_ length: Int, _ part: Range<Int>) async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: length)
        video.isNumbered = false
        try await video.use { url in
            let folder = url.deletingLastPathComponent()
            let project = try await Library(folder: folder.appending(path: "Projects")).create(from: url, name: "Film.mov", targetRatio: .portrait).project
            var editor = ProjectEditor(project)
            var pick = RangePick(project)
            pick.step(.start, seconds: 5)
            #expect(pick.range == part)
            editor.update { $0.startSearch(in: pick.range) }
            let (source, proxy) = (try await Source(url: url), folder.appending(path: "proxy"))
            let result = try await ProxyPass(source, range: pick.range, folder: proxy).run()
            editor.finishSearch(cuts: result.cuts)
            #expect(editor.project.state == .ready && editor.project.shots.map(\.frames) == [part])
            #expect(try await PreviewFilm(source, range: part, proxy: proxy).range == part)
            let film = folder.appending(path: "film.mp4")
            #expect(try await Export(source, editor.project, size: .social, codec: .h264).run(to: film).frames == part.count)
            #expect(try await Source(url: film).timeline.length == part.count)
        }
    }
}
