// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreMedia
import Testing
@testable import ReframeCore

struct TimelineTests {
    /// Part of the media from `from` to `to`, shown at `at`, all in ticks of `timescale`.
    func segment(_ from: Int64, _ to: Int64, at: Int64, _ timescale: Int32 = 600, lasting: Int64? = nil) -> CMTimeMapping {
        CMTimeMapping(
            source: CMTimeRange(start: CMTime(value: from, timescale: timescale), end: CMTime(value: to, timescale: timescale)),
            target: CMTimeRange(start: CMTime(value: at, timescale: timescale), duration: CMTime(value: lasting ?? to - from, timescale: timescale))
        )
    }

    /// 25 pictures per second, 24 ticks each.
    func timeline(_ segments: [CMTimeMapping], count: Int64 = 100) throws -> Timeline {
        try Timeline(index: FrameIndex(timescale: 600, pictures: pictures((0 ... count).map { $0 * 24 }), segments: segments))
    }

    @Test func frameZeroIsThePictureTheEditListCutsInto() throws {
        // Shown from the last tick of picture 10 on.
        let timeline = try timeline([segment(10 * 24 + 23, 50 * 24, at: 0)])
        #expect(timeline.zero == CMTime(value: -23, timescale: 600))
        #expect(timeline.length == 40)
        #expect(timeline.pictures.prefix(2) == [PictureSpan(start: 0, duration: 24), PictureSpan(start: 24, duration: 24)])
        #expect(timeline.isConstant)
        #expect(timeline.time(of: 1) == CMTime(value: 1, timescale: 600))
    }

    @Test func aPictureThatEndsWhereTheEditListStartsIsNotShown() throws {
        let timeline = try timeline([segment(10 * 24, 50 * 24, at: 0)])
        #expect(timeline.zero == .zero)
        #expect(timeline.length == 40)
    }

    @Test func anEmptyBeginningMovesTimeZero() throws {
        let timeline = try timeline([segment(12, 50 * 24, at: 300)])
        #expect(timeline.zero == CMTime(value: 288, timescale: 600))
        #expect(timeline.length == 50)
    }

    @Test func lengthEndsWithTheLastPicture() throws {
        #expect(try timeline([segment(0, 50 * 24 + 11, at: 0)]).length == 50)
        #expect(try timeline([segment(0, 50 * 24 + 12, at: 0)]).length == 51)
        #expect(try timeline([segment(0, 5, at: 0)]).length == 1)
        // The edit list ends after the media.
        #expect(try timeline([segment(0, 200 * 24, at: 0)]).length == 100)
    }

    @Test func segmentsFollowEachOther() throws {
        let timeline = try timeline([segment(48 * 24, 60 * 24, at: 0), segment(10 * 24, 20 * 24, at: 12 * 24)])
        #expect(timeline.length == 22)
        #expect(timeline.rate == FrameRate(25))
        #expect(timeline.isConstant)
        #expect((0 ..< 22).map { timeline.picture(at: $0) } == Array(0 ..< 22))
        #expect(timeline.pictures[12] == PictureSpan(start: 12 * 24, duration: 24))
    }

    /// A part may begin in the middle of a group, and its first picture still needs all from the keyframe on.
    @Test func howFarThePicturesAreFromTheirKeyframe() throws {
        let index = FrameIndex(timescale: 600, pictures: pictures((0 ... 100).map { $0 * 24 }), segments: [
            segment(90 * 24, 95 * 24, at: 0), segment(40 * 24, 60 * 24, at: 5 * 24), segment(48 * 24, 50 * 24, at: 25 * 24),
        ], keyframes: [0, 48 * 24])
        let timeline = try Timeline(index: index)
        let expected = Array(42 ..< 47) + Array(40 ..< 48) + Array(0 ..< 12) + [0, 1]
        #expect(timeline.pictures.indices.map { timeline.picturesFromKeyframe(to: $0) } == expected)
    }

    @Test func aLaterSegmentShowsOnlyTheRestOfItsFirstPicture() throws {
        // Picture 40 is shown for its last 8 ticks: frames 10 and 11 are pictures 40 and 41.
        let timeline = try timeline([segment(0, 240, at: 0), segment(40 * 24 + 16, 60 * 24, at: 240)])
        #expect(timeline.pictures[10] == PictureSpan(start: 240, duration: 8))
        #expect(timeline.pictures[11] == PictureSpan(start: 248, duration: 24))
        #expect(timeline.rate == FrameRate(25))
        // Frame 10 shows what starts before 10.5 frames, that is 252 ticks.
        #expect(timeline.picture(at: 9) == 9)
        #expect(timeline.picture(at: 10) == 11)
    }

    @Test func fractionsOfATickAreKept() throws {
        // 0.417 s are 250.2 ticks of the media, in which picture 10 starts at 250.
        let part = { (from: CMTime, at: Int64, lasting: Int64) in
            let duration = CMTime(value: lasting, timescale: 1000)
            return CMTimeMapping(source: CMTimeRange(start: from, duration: duration), target: CMTimeRange(start: CMTime(value: at, timescale: 1000), duration: duration))
        }
        let index = FrameIndex(timescale: 600, pictures: pictures((0 ... 90).map { TestVideo.roundedTick($0, (24000, 1001), 600) }), segments: [
            part(.zero, 0, 417), part(CMTime(value: 751, timescale: 600), 417, 400),
        ])
        let timeline = try Timeline(index: index)
        #expect(timeline.timescale == 3000)
        #expect(timeline.pictures[10] == PictureSpan(start: 1250, duration: 1))
        #expect(timeline.pictures[11].start == 1251)
        #expect(timeline.picture(at: 10) == 11)
        #expect(timeline.picture(shownAt: CMTime(value: 1250, timescale: 3000), after: 9) == 10)
        #expect(timeline.picture(shownAt: CMTime(value: 1251, timescale: 3000), after: 10) == 11)
    }

    @Test func blackInAPauseIsNoPicture() throws {
        // The decoder hands out black where the pause begins, however close the next picture is.
        for pause in [Int64(1), 5, 23, 120] {
            let timeline = try timeline([segment(0, 480, at: 0), segment(720, 960, at: 480 + pause)])
            #expect(timeline.picture(shownAt: CMTime(value: 480, timescale: 600), after: 19) == nil)
            #expect(timeline.picture(shownAt: CMTime(value: 480 + pause, timescale: 600), after: 19) == 20)
        }
    }

    @Test func manyCutsDoNotBendTheRate() throws {
        let ticks = (0 ... Int64(400)).map { $0 * 1001 }
        let segments = (0 ..< 30).map { segment(Int64($0) * 10010 + 500, Int64($0) * 10010 + 5500, at: Int64($0) * 5000, 30000) }
        let index = FrameIndex(timescale: 30000, pictures: pictures(ticks), segments: segments)
        #expect(try Timeline(index: index).rate == FrameRate(30000, 1001))
    }

    @Test func otherSpeedsAreRefused() {
        for lasting in [Int64(600), 2400, 1195] {
            #expect { try timeline([segment(0, 1200, at: 0, lasting: lasting)]) } throws: { if case SourceError.changedSpeed = $0 { true } else { false } }
        }
    }

    @Test func aVideoWithoutPicturesIsRefused() {
        #expect { try timeline([]) } throws: { if case SourceError.noPictures = $0 { true } else { false } }
        #expect { try timeline([segment(5000, 6000, at: 0)]) } throws: { if case SourceError.noPictures = $0 { true } else { false } }
    }

    @Test func onlyFrameZeroIsFixed() throws {
        // The second picture starts a tenth of a frame after the first. Frame 0 is the first picture all the same.
        var ticks: [Int64] = [0, 2]
        for number in 1 ... 100 { ticks.append(Int64(number) * 24) }
        let timeline = try Timeline(ticks: ticks, timescale: 600)
        #expect(timeline.rate == FrameRate(25))
        #expect((0 ... 3).map { timeline.picture(at: $0) } == [0, 2, 3, 4])
    }

    @Test func oneSinglePicture() throws {
        #expect(try Timeline(ticks: [0, 24], timescale: 600).length == 1)
        #expect(try Timeline(ticks: [0, 24], timescale: 600).rate == FrameRate(25))
    }

    @Test func durationsComeFromTheShownOrder() {
        // As a file stores them: decoding order, durations of the decoding order.
        let decoded = [(0, 20), (90, 30), (50, 40), (20, 30)].map { PictureSpan(start: $0.0, duration: $0.1) }
        #expect(FrameIndex.inShownOrder(decoded) == [(0, 20), (20, 30), (50, 40), (90, 30)].map { PictureSpan(start: $0.0, duration: $0.1) })
    }
}
