// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Synchronization
import Testing
import VideoToolbox
@testable import ReframeCore

extension FrameSource {
    /// The numbers in the pictures. Checks on the way that the frames are counted without a gap.
    func numbers() async throws -> [Int?] {
        var numbers: [Int?] = []
        for try await frame in self {
            #expect(frame.number == range.lowerBound + numbers.count)
            numbers.append(NumberStrip.read(frame.pixelBuffer))
        }
        return numbers
    }
}

extension TestVideo {
    /// The picture each frame has to show, worked out from the recipe alone and one by one.
    func expected(_ rate: FrameRate, length: Int) -> [Int?] {
        let from = shown?.lowerBound ?? ticks[0]
        let first = ticks.lastIndex { $0 <= from }!
        return (0 ..< length).map { frame in
            if frame == 0 { return first }
            return (first ..< count).last {
                2 * (ticks[$0] - ticks[first]) * Int64(rate.numerator) < Int64(2 * frame + 1) * Int64(timescale) * Int64(rate.denominator)
            }
        }
    }
}

/// What 25 frames per second show of pictures that start at these ticks of 1/600 s, one by one.
func shown(_ pictures: [(at: Int64, number: Int)], until end: Int64) -> [Int?] {
    (0 ..< (2 * end + 24) / 48).map { frame in pictures.last { 2 * $0.at < (2 * frame + 1) * 24 }?.number }
}

/// Keyframes with pictures that are stored after them and shown before them.
func openGroups(_ source: Source) async throws -> Int {
    let track = try #require(try await source.asset.loadTrack(withTrackID: source.trackID))
    let cursor = try #require(track.makeSampleCursorAtFirstSampleInDecodeOrder())
    var (keyframe, found, isCounted) = (CMTime.negativeInfinity, 0, false)
    repeat {
        let info = cursor.currentSampleSyncInfo
        if info.sampleIsFullSync.boolValue || info.sampleIsPartialSync.boolValue {
            (keyframe, isCounted) = (cursor.presentationTimeStamp, false)
        } else if cursor.presentationTimeStamp < keyframe, !isCounted {
            (found, isCounted) = (found + 1, true)
        }
    } while cursor.stepInDecodeOrder(byCount: 1) == 1
    return found
}

/// Pictures that a decoder leaves out, in a video from zero with 25 a second.
final class LeftOut: Sendable {
    private let pictures: Mutex<Set<Int>>

    init(_ pictures: some Sequence<Int>) { self.pictures = Mutex(Set(pictures)) }

    /// Each of them only the first time.
    var once: @Sendable (CMTime) -> Bool {
        { time in self.pictures.withLock { $0.remove(Self.number(time)) != nil } }
    }

    var isEmpty: Bool { pictures.withLock { $0.isEmpty } }

    static func number(_ time: CMTime) -> Int { Int((time.seconds * 25 + 0.01).rounded(.down)) }
}

/// One after the other: the encoder of a Mac takes only so many videos at once.
@Suite(.serialized, .timeLimit(.minutes(2)), .needs(.h264)) struct FrameSourceTests {
    @Test(arguments: FrameRate.standard, [Int32(600), 1000, 90000]) func constantRate(_ rate: FrameRate, _ timescale: Int32) async throws {
        let video = TestVideo.constant((Int64(rate.numerator), Int64(rate.denominator)), timescale: timescale, count: 300)
        try await video.use { url in
            let source = try await Source(url: url)
            #expect(source.timeline.rate == rate)
            #expect(source.timeline.isConstant)
            #expect(source.timeline.zero == .zero)
            #expect(try await source.frames().numbers() == Array(0 ..< 300))
        }
    }

    @Test func missingPictures() async throws {
        var video = TestVideo.constant((30000, 1001), timescale: 600, count: 400)
        video.ticks = video.ticks.enumerated().filter { $0.offset % 9 != 1 && !(100 ..< 112).contains($0.offset) }.map(\.element)
        try await video.use { url in
            let source = try await Source(url: url)
            #expect(source.timeline.rate == FrameRate(30000, 1001))
            #expect(source.timeline.length == 400)
            #expect(try await source.frames().numbers() == video.expected(source.timeline.rate, length: 400))
        }
    }

    @Test func variableRate() async throws {
        var ticks: [Int64] = [0]
        for number in 0 ..< 300 { ticks.append(ticks.last! + [20, 21, 25, 13, 19, 48, 5][number * number % 7]) }
        let video = TestVideo(timescale: 600, ticks: ticks)
        try await video.use { url in
            let source = try await Source(url: url)
            let timeline = source.timeline
            #expect(!timeline.isConstant)
            #expect(timeline.pictures == pictures(ticks))
            let expected = video.expected(timeline.rate, length: timeline.length)
            #expect(Set(expected).count < expected.count)
            #expect(try await source.frames().numbers() == expected)
            // The same frames, whichever one the decoder starts at.
            for start in stride(from: 1, to: timeline.length, by: 17) {
                #expect(try await source.frames(start ..< min(start + 5, timeline.length)).numbers() == Array(expected[start ..< min(start + 5, timeline.length)]))
            }
        }
    }

    @Test func startAtAnyFrame() async throws {
        // Longer than one group of pictures that depend on each other, with pictures stored out of order.
        try await TestVideo.constant((30000, 1001), timescale: 30000, count: 110).use { url in
            let source = try await Source(url: url)
            let track = try #require(try await source.asset.loadTrack(withTrackID: source.trackID))
            let cursor = try #require(track.makeSampleCursorAtFirstSampleInDecodeOrder())
            cursor.stepInDecodeOrder(byCount: 1)
            try #require(cursor.presentationTimeStamp > CMTime(value: 1001, timescale: 30000), "the video has no B-frames")
            for start in 0 ..< 110 {
                #expect(try await source.frames(start ..< start + 2).numbers() == Array(start ..< min(start + 2, 110)))
            }
            #expect(try await source.frames(110 ..< 120).numbers().isEmpty)
            #expect(try await source.frames(-5 ..< 1).numbers() == [0])
        }
    }

    @Test(arguments: [AVVideoCodecType.h264, .hevc]) func editListFromTheMiddleOfAPicture(_ codec: AVVideoCodecType) async throws {
        guard codec == .h264 ? true : await Capability.hevc8.isThere else { return }
        var video = TestVideo.constant((24000, 1001), timescale: 24000, count: 120)
        video.codec = codec
        video.shown = 10 * 1001 + 700 ..< 100 * 1001 + 300
        video.soundStart = 20 * 1001
        try await video.use { url in
            let source = try await Source(url: url)
            let timeline = source.timeline
            #expect(timeline.rate == FrameRate(24000, 1001))
            #expect(timeline.zero == CMTime(value: -700, timescale: 24000))
            #expect(timeline.length == 90)
            #expect(try await source.frames().numbers() == Array(10 ..< 100))
            #expect(try await source.frames(0 ..< 1).numbers() == [10])
            #expect(try await source.frames(1 ..< 3).numbers() == [11, 12])
            // The sound starts ten frames after the first picture, measured from its own start.
            let sound = try #require(source.facts.sound)
            #expect(abs((sound.start.cmTime - timeline.time(of: 10)).seconds) < 0.0001)
        }
    }

    @Test func soundOffset() async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 50)
        video.soundStart = 150
        try await video.use { url in
            let sound = try #require(try await Source(url: url).facts.sound)
            #expect(sound.codec == "lpcm")
            #expect(sound.sampleRate == 48000)
            #expect(sound.channels == 1)
            #expect(sound.start.cmTime == CMTime(value: 150, timescale: 600))
            #expect(sound.duration.cmTime == CMTime(value: 1050, timescale: 600))
        }
    }

    @Test func twoSegments() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 100).use { url in
            let target = url.deletingLastPathComponent().appendingPathComponent("two.mov")
            let part = { (from: Int64, to: Int64) in CMTimeRange(start: CMTime(value: from, timescale: 600), end: CMTime(value: to, timescale: 600)) }
            // The first part starts in picture 5, the second goes back and starts in picture 2.
            try await splice(url, [part(5 * 24 + 6, 30 * 24 + 6), part(2 * 24 + 5, 20 * 24)], pause: CMTime(value: 60, timescale: 600), to: target)
            let source = try await Source(url: target)
            #expect(source.facts.edits.count == 3)
            #expect(source.facts.edits.first?.mediaStart == nil)
            #expect(source.timeline.zero == CMTime(value: 54, timescale: 600))
            #expect(source.timeline.rate == FrameRate(25))
            // Pictures 5 to 29, then six ticks of 30. Picture 2 follows at 25.25 frames, picture 3 at 26.04.
            let expected = Array(5 ..< 30) + Array(2 ..< 20)
            #expect(try await source.frames().numbers() == expected)
            for start in expected.indices { #expect(try await source.frames(start ..< start + 1).numbers() == [expected[start]]) }
        }
    }

    /// The edit list counts in 1/1000 s and the pictures in 1/600 s, so a part ends a fraction of a tick inside the next
    /// picture. The decoder hands that one out as well.
    @Test func editListInAnotherTimeBase() async throws {
        let video = TestVideo.constant((24000, 1001), timescale: 600, count: 90)
        try await video.use { url in
            let target = url.deletingLastPathComponent().appendingPathComponent("thousandths.mov")
            let part = { (from: Int, to: Int) in CMTimeRange(start: video.time(video.ticks[from]), end: video.time(video.ticks[to])) }
            let parts = [(0, 10), (30, 41), (50, 62), (5, 18), (70, 87)]
            try await splice(url, parts.map(part), timescale: 1000, to: target)
            let source = try await Source(url: target)
            let expected = parts.flatMap { Array($0.0 ..< $0.1) }
            #expect(source.timeline.rate == FrameRate(24000, 1001))
            #expect(try await source.frames().numbers() == expected)
            for start in expected.indices { #expect(try await source.frames(start ..< start + 1).numbers() == [expected[start]]) }
        }
    }

    /// Cameras count pictures in 1/24000 s and the movie around them in 1/600 s.
    @Test(arguments: [nil, Int64(5), 100]) func editListInACoarserTimeBase(_ pause: Int64?) async throws {
        let video = TestVideo.constant((24000, 1001), timescale: 24000, count: 90)
        try await video.use { url in
            let target = url.deletingLastPathComponent().appendingPathComponent("coarse.mov")
            let part = { (from: Int, to: Int) in CMTimeRange(start: video.time(video.ticks[from]), end: video.time(video.ticks[to])) }
            let parts = [(0, 10), (30, 41), (50, 62), (5, 18), (70, 87)]
            // The first part lasts 250.25 ticks of the movie and ends after 250.
            let begin = CMTime(value: 250, timescale: 600)
            try await splice(url, parts.map(part), timescale: 600, pause: pause.map { CMTime(value: $0, timescale: 600) }, at: begin, to: target)
            let source = try await Source(url: target)
            #expect(source.facts.edits.count == parts.count + (pause == nil ? 0 : 1))
            #expect(source.timeline.rate == FrameRate(24000, 1001))
            // A pause of 100 ticks is as long as four frames, one of 5 only a fifth.
            let expected = Array(0 ..< 10) + Array(repeating: 9, count: pause == 100 ? 4 : 0) + parts.dropFirst().flatMap { Array($0.0 ..< $0.1) }
            #expect(try await source.frames().numbers() == expected)
            for start in expected.indices { #expect(try await source.frames(start ..< start + 1).numbers() == [expected[start]]) }
        }
    }

    @Test func aPauseBetweenPicturesIsNotAPicture() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 60).use { url in
            let target = url.deletingLastPathComponent().appendingPathComponent("pause.mov")
            let part = { (from: Int64, to: Int64) in CMTimeRange(start: CMTime(value: from * 24, timescale: 600), end: CMTime(value: to * 24, timescale: 600)) }
            try await splice(url, [part(0, 20), part(30, 40)], pause: CMTime(value: 5 * 24, timescale: 600), at: CMTime(value: 20 * 24, timescale: 600), to: target)
            let source = try await Source(url: target)
            // The decoder shows black there. The Timeline holds the last picture.
            let expected = Array(0 ..< 20) + Array(repeating: 19, count: 5) + Array(30 ..< 40)
            #expect(try await source.frames().numbers() == expected)
            for start in expected.indices { #expect(try await source.frames(start ..< start + 1).numbers() == [expected[start]]) }
        }
    }

    @Test(arguments: [Int64(1), 5, 12, 23]) func aPauseShorterThanAPicture(_ pause: Int64) async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 60).use { url in
            let target = url.deletingLastPathComponent().appendingPathComponent("short.mov")
            let part = { (from: Int64, to: Int64) in CMTimeRange(start: CMTime(value: from * 24, timescale: 600), end: CMTime(value: to * 24, timescale: 600)) }
            try await splice(url, [part(0, 20), part(30, 40)], pause: CMTime(value: pause, timescale: 600), at: CMTime(value: 480, timescale: 600), to: target)
            let source = try await Source(url: target)
            let pictures = (0 ..< 20).map { (at: Int64($0) * 24, number: $0) } + (0 ..< 10).map { (at: 480 + pause + Int64($0) * 24, number: 30 + $0) }
            let expected = shown(pictures, until: 720 + pause)
            #expect(source.timeline.length == expected.count)
            #expect(try await source.frames().numbers() == expected)
            for start in expected.indices { #expect(try await source.frames(start ..< start + 1).numbers() == [expected[start]]) }
        }
    }

    @Test func aPauseAfterALongPicture() async throws {
        // Picture 10 stands for 12 frames, the pause after it lasts 5.
        let ticks = (0 ... Int64(10)).map { $0 * 24 } + (0 ... Int64(30)).map { 528 + $0 * 24 }
        var video = TestVideo(timescale: 600, ticks: ticks)
        // The second part takes along all pictures from the last keyframe on. Without one at its start, they would be in
        // the file twice, and the second time they would lie where picture 10 has to stand.
        video.keyframeInterval = 1
        try await video.use { url in
            let target = url.deletingLastPathComponent().appendingPathComponent("long.mov")
            let part = { (from: Int64, to: Int64) in CMTimeRange(start: CMTime(value: from, timescale: 600), end: CMTime(value: to, timescale: 600)) }
            try await splice(url, [part(0, 528), part(528, 1008)], pause: CMTime(value: 120, timescale: 600), at: CMTime(value: 528, timescale: 600), to: target)
            try #require(try await keyframes(target) == Array(0 ..< 31), "the file does not hold every picture once")
            let source = try await Source(url: target)
            #expect(source.timeline.rate == FrameRate(25))
            let expected = Array(0 ..< 10) + Array(repeating: 10, count: 17) + Array(11 ..< 31)
            #expect(try await source.frames().numbers() == expected)
            for start in expected.indices { #expect(try await source.frames(start ..< start + 1).numbers() == [expected[start]]) }
        }
    }

    /// Only HEVC: asked for the same, the encoder for H.264 marks no keyframe but the first.
    @Test(.needs(.hevc8)) func groupsThatReachOverAKeyframe() async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 150)
        (video.codec, video.hasOpenGroups) = (.hevc, true)
        try await video.use { url in
            let source = try await Source(url: url)
            try #require(try await openGroups(source) > 0, "the encoder closed every group")
            #expect(try await source.frames().numbers() == Array(0 ..< 150))
            for start in 0 ..< 150 { #expect(try await source.frames(start ..< start + 1).numbers() == [start]) }
        }
    }

    @Test func anotherSpeedIsRefused() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 50).use { url in
            let target = url.deletingLastPathComponent().appendingPathComponent("slow.mov")
            let half = CMTime(value: 600, timescale: 600)
            try await splice(url, [CMTimeRange(start: .zero, duration: half)], firstPartLasts: CMTime(value: 1200, timescale: 600), to: target)
            await #expect { try await Source(url: target) } throws: { if case SourceError.changedSpeed = $0 { true } else { false } }
        }
    }

    @Test func cancelling() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 200).use { url in
            let frames = try await Source(url: url).frames()
            let task = Task {
                var seen = 0
                for try await _ in frames {
                    seen += 1
                    if seen == 10 { withUnsafeCurrentTask { $0?.cancel() } }
                }
                return seen
            }
            await #expect(throws: CancellationError.self) { try await task.value }
        }
    }

    /// The frames of a damaged video. Every good number is the frame's own, every replaced one that of a frame before.
    func framesOfDamaged(_ source: Source, _ range: Range<Int>? = nil) async throws -> [(shown: Int?, isReplaced: Bool)] {
        var all: [(shown: Int?, isReplaced: Bool)] = []
        for try await frame in source.frames(range) {
            #expect(frame.number == (range?.lowerBound ?? 0) + all.count)
            all.append((NumberStrip.read(frame.pixelBuffer), frame.isReplaced))
            #expect(frame.isReplaced == (all.last?.shown != frame.number))
        }
        return all
    }

    @Test(arguments: [AVVideoCodecType.h264, .hevc, .proRes422]) func aDamagedPictureIsReplaced(_ codec: AVVideoCodecType) async throws {
        switch codec {
        case .hevc: guard await Capability.hevc8.isThere else { return }
        case .proRes422: guard await Capability.prores422.isThere else { return }
        default: break
        }
        var video = TestVideo.constant((25, 1), timescale: 600, count: 150)
        video.codec = codec
        for picture in [20, 21, 22, 23, 100] {
            try await video.use { url in
                try await damage(url, [picture])
                let key = try #require(try await keyframes(url).first { $0 > picture })
                let source = try await Source(url: url)
                let frames = try await framesOfDamaged(source)
                #expect(frames.count == 150)
                let replaced = frames.indices.filter { frames[$0].isReplaced }
                #expect(replaced.contains(picture))
                // Pictures that need the damaged one are lost with it, but nothing from the next keyframe on.
                #expect(replaced.allSatisfy { (picture - 5 ..< key).contains($0) }, "\(picture): \(replaced)")
                if codec == .proRes422 { #expect(replaced == [picture]) }
                // The one before stays.
                #expect(replaced == Array(replaced[0] ..< replaced[0] + replaced.count))
                #expect(replaced.allSatisfy { frames[$0].shown == replaced[0] - 1 })
                // The same, wherever the decoder starts.
                for start in stride(from: picture - 3, through: key, by: 5) {
                    let part = try await framesOfDamaged(source, start ..< start + 2)
                    #expect(part.map(\.shown) == frames[start ..< start + 2].map(\.shown), "\(picture) from \(start)")
                }
            }
        }
    }

    @Test func aDamagedKeyframeTakesItsGroupWithIt() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 200).use { url in
            let keys = try await keyframes(url)
            try #require(keys.count > 3)
            try await damage(url, [0, keys[2]])
            let source = try await Source(url: url)
            let frames = try await framesOfDamaged(source)
            // Nothing comes before the first group, so its frames show the first good picture.
            let expected = Array(repeating: keys[1], count: keys[1]) + Array(keys[1] ..< keys[2]) + Array(repeating: keys[2] - 1, count: keys[3] - keys[2]) + Array(keys[3] ..< 200)
            #expect(frames.map(\.shown) == expected)
            #expect(try await framesOfDamaged(source, keys[2] + 7 ..< keys[2] + 9).map(\.shown) == [keys[2] - 1, keys[2] - 1])
            #expect(try await framesOfDamaged(source, 3 ..< 5).map(\.shown) == [keys[1], keys[1]])
        }
    }

    @Test func nothingMoreIsAnError() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 200).use { url in
            let key = try await keyframes(url)[2]
            try await damage(url, key ..< 200)
            let source = try await Source(url: url)
            await #expect { _ = try await framesOfDamaged(source) } throws: {
                if case let SourceError.readFailed(frame, _) = $0 { (key - 5 ... key).contains(frame) } else { false }
            }
            // The good part can still be used.
            #expect(try await source.frames(0 ..< key - 5).numbers() == Array(0 ..< key - 5))
        }
    }

    /// Every ninth picture needs only the ones nine before it. It is stored before the eight between them, and those need
    /// both and the one in their middle. No encoder of a Mac makes groups like that, so the file comes from ffmpeg:
    ///
    ///     ffmpeg -f lavfi -i "color=c=gray:s=320x180:r=25:d=6,format=yuv420p,geq=lum='if(gte(Y,150),if(eq(mod(floor(N/
    ///     pow(2,floor(X*18/320))),2),lt(Y,165)),235,16),60+mod(X+2*N,120))':cb=128:cr=128" -c:v libx264 -crf 26 -bf 8
    ///     -x264-params b-adapt=0:b-pyramid=normal:keyint=75:min-keyint=75:scenecut=0:weightp=0
    ///     -bsf:v filter_units=remove_types=6 -video_track_timescale 600 long-b-groups.mov
    @Test func damageInALongGroup() async throws {
        let file = try #require(Bundle.module.url(forResource: "long-b-groups", withExtension: "mov"))
        for picture in [22, 24, 58] {
            try await withTemporaryFolder { folder in
                let url = folder.appendingPathComponent("test.mov")
                try FileManager.default.copyItem(at: file, to: url)
                try await damage(url, [picture])
                let source = try await Source(url: url)
                let frames = try await framesOfDamaged(source)
                #expect(frames.count == 150)
                let replaced = frames.indices.filter { frames[$0].isReplaced }
                #expect(replaced.contains(picture))
                // The ninth sometimes comes although nothing after it does, so it does not count. At the keyframe all is well.
                let group = picture / 9 * 9
                #expect(replaced.allSatisfy { (group + 1 ..< 75).contains($0) }, "\(replaced)")
                for start in Array(group ... group + 11) + [73, 74, 75] {
                    #expect(try await framesOfDamaged(source, start ..< start + 2).map(\.shown) == frames[start ..< start + 2].map(\.shown), "\(picture) from \(start)")
                }
            }
        }
    }

    /// The last picture stays if no more than a second is missing.
    @Test(.needs(.prores422)) func aDamagedEnd() async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 150)
        video.codec = .proRes422
        for good in [149, 125, 124] {
            try await video.use { url in
                try await damage(url, good ..< 150)
                let source = try await Source(url: url)
                let starts = [good - 1, good, good + 1, 137, 149].filter { $0 < 150 }
                if good == 124 {
                    for start in [0] + starts {
                        await #expect("from \(start)") { _ = try await framesOfDamaged(source, start ..< 150) } throws: {
                            if case let SourceError.readFailed(frame, _) = $0 { frame == max(start, good) } else { false }
                        }
                    }
                } else {
                    #expect(try await framesOfDamaged(source).map(\.shown) == Array(0 ..< good) + Array(repeating: good - 1, count: 150 - good))
                    for start in starts {
                        #expect(try await framesOfDamaged(source, start ..< 150).map(\.shown) == (start ..< 150).map { min($0, good - 1) }, "from \(start)")
                    }
                }
            }
        }
    }

    /// The reader decodes ahead and gives up at a damaged picture. If the good ones before it are fetched slowly, as on a
    /// busy phone, it does not hand them out any more.
    @Test(arguments: [AVVideoCodecType.h264, .hevc, .proRes422], [60, 119]) func fetchingSlowlyLosesNoGoodPicture(_ codec: AVVideoCodecType, _ damaged: Int) async throws {
        switch codec {
        case .hevc: guard await Capability.hevc8.isThere else { return }
        case .proRes422: guard await Capability.prores422.isThere else { return }
        default: break
        }
        var video = TestVideo.constant((25, 1), timescale: 600, count: 120)
        video.codec = codec
        try await video.use { url in
            try await damage(url, [damaged])
            let source = try await Source(url: url)
            let range = damaged - 10 ..< min(damaged + 10, 120)
            let frames = try await framesOfDamaged(source, range)
            #expect(frames[10].isReplaced)
            if codec == .proRes422 { #expect(frames.map(\.shown) == range.map { $0 == damaged ? damaged - 1 : $0 }) }
            for start in [range.lowerBound, damaged - 1, damaged] {
                let slow = try await FrameSource.$onFetch.withValue({ usleep(20_000) }) { try await framesOfDamaged(source, start ..< range.upperBound) }
                #expect(slow.map(\.shown) == frames.dropFirst(start - range.lowerBound).map(\.shown), "from \(start)")
            }
        }
    }

    /// The file is good, so every frame is its own picture or there is an error, whenever the decoder fails and for how long.
    @Test(arguments: [1, 2, 5, 20, 63, 70, 200]) func aDecoderThatFailsForAMoment(_ length: Int) async throws {
        final class Counter: Sendable { let calls = Mutex(0) }
        try await TestVideo.constant((25, 1), timescale: 600, count: 60).use { url in
            let source = try await Source(url: url)
            for first in [0, 1, 2, 20, 50, 57, 58, 59] {
                let counter = Counter()
                let fail: @Sendable () throws -> Void = {
                    let call = counter.calls.withLock { $0 += 1; return $0 - 1 }
                    if (first ..< first + length).contains(call) { throw NSError(domain: AVFoundationErrorDomain, code: AVError.decodeFailed.rawValue) }
                }
                try await FrameSource.$onFetch.withValue(fail) {
                    do {
                        let frames = try await framesOfDamaged(source)
                        #expect(frames.map(\.shown) == Array(0 ..< 60), "\(length) from \(first)")
                    } catch SourceError.readFailed(let frame, _) {
                        // It gives up only if the decoder still fails when it is asked for a picture that was good before.
                        #expect(length > 5 || first + length > 59, "\(length) from \(first) stopped at \(frame)")
                    }
                }
            }
        }
    }

    /// How often a decoder starts for all frames, which have to come without an error.
    func starts(_ frames: FrameSource) async throws -> Int {
        final class Counter: Sendable { let starts = Mutex(0) }
        let counter = Counter()
        try await FrameSource.$onStart.withValue({ counter.starts.withLock { $0 += 1 } }) { for try await _ in frames {} }
        return counter.starts.withLock { $0 }
    }

    /// On a busy Mac the reader now and then leaves out a good picture and goes on with the next one, without an error.
    @Test(arguments: [0 ..< 60, 13 ..< 47], [1, 2, 25]) func aPictureTheDecoderLeavesOutIsAskedForAgain(_ range: Range<Int>, _ length: Int) async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 60).use { url in
            let frames = try await Source(url: url).frames(range)
            for first in stride(from: range.lowerBound, to: range.upperBound, by: length == 25 ? 9 : 1) {
                let numbers = try await FrameSource.$isLeftOut.withValue(LeftOut(first ..< first + length).once) { try await frames.numbers() }
                #expect(numbers == Array(range), "from \(first)")
                // Once for all, once for the missing one and once to go on. The first one needs the next as a proof.
                let count = try await FrameSource.$isLeftOut.withValue(LeftOut(first ..< first + length).once) { try await starts(frames) }
                #expect(count <= 4, "from \(first)")
            }
        }
    }

    /// If it does not come at the second attempt either, it is replaced, and the frame says so.
    @Test(arguments: [1, 30, 59]) func aPictureThatNeverComesIsReplaced(_ missing: Int) async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 60).use { url in
            let source = try await Source(url: url)
            try await FrameSource.$isLeftOut.withValue({ LeftOut.number($0) == missing }) {
                let frames = try await framesOfDamaged(source)
                #expect(frames.map(\.shown) == (0 ..< 60).map { $0 == missing ? missing - 1 : $0 })
                #expect(frames.indices.filter { frames[$0].isReplaced } == [missing])
                #expect(try await starts(source.frames()) <= 12)
            }
        }
    }

    /// Where the file has no picture, none is missing: the decoder starts once.
    @Test func aGapInTheFileIsNothingLeftOut() async throws {
        var ticks: [Int64] = [0]
        for number in 0 ..< 100 { ticks.append(ticks.last! + [20, 21, 25, 13, 19, 48, 5][number * number % 7]) }
        try await TestVideo(timescale: 600, ticks: ticks).use { url in
            let frames = try await Source(url: url).frames()
            #expect(try await starts(frames) == 1)
        }
        var video = TestVideo.constant((25, 1), timescale: 600, count: 100)
        video.ticks = video.ticks.enumerated().filter { $0.offset % 9 != 1 && !(50 ..< 62).contains($0.offset) }.map(\.element)
        try await video.use { url in
            #expect(try await starts(Source(url: url).frames()) == 1)
            let target = url.deletingLastPathComponent().appendingPathComponent("pause.mov")
            let part = { (from: Int64, to: Int64) in CMTimeRange(start: CMTime(value: from * 24, timescale: 600), end: CMTime(value: to * 24, timescale: 600)) }
            try await splice(url, [part(0, 20), part(30, 40)], pause: CMTime(value: 5 * 24, timescale: 600), at: CMTime(value: 20 * 24, timescale: 600), to: target)
            // One decoder for each part, because one for both now and then hangs.
            #expect(try await starts(Source(url: target).frames()) == 2)
        }
    }

    /// Here the reader leaves pictures out and calls it a success, or gives up with good ones still in its hands.
    @Test(arguments: [1, 2, 5]) func aDamagedEndOfAGroup(_ damaged: Int) async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 150).use { url in
            try await damage(url, 150 - damaged ..< 150)
            let source = try await Source(url: url)
            let frames = try await framesOfDamaged(source)
            #expect(frames.count == 150)
            #expect(frames.last?.isReplaced == true)
            for start in 135 ..< 150 {
                #expect(try await framesOfDamaged(source, start ..< 150).map(\.shown) == frames[start...].map(\.shown), "from \(start)")
            }
        }
    }

    /// How often the decoder starts to get the frames.
    func counted(_ source: Source, _ range: Range<Int>) async throws -> (frames: [(shown: Int?, isReplaced: Bool)]?, starts: Int) {
        final class Counter: Sendable { let starts = Mutex(0) }
        let counter = Counter()
        let frames = try await FrameSource.$onStart.withValue({ counter.starts.withLock { $0 += 1 } }) { () -> [(shown: Int?, isReplaced: Bool)]? in
            do {
                return try await framesOfDamaged(source, range)
            } catch SourceError.readFailed {
                return nil
            }
        }
        return (frames, counter.starts.withLock { $0 })
    }

    @Test(.needs(.prores422), arguments: [125, 250]) func startInTheMiddleOfLongDamage(_ damaged: Int) async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: damaged + 50)
        video.codec = .proRes422
        try await video.use { url in
            try await damage(url, 40 ..< 40 + damaged)
            let source = try await Source(url: url)
            let (frames, starts) = try await counted(source, damaged - 10 ..< damaged + 45)
            #expect(frames?.map(\.shown) == Array(repeating: 39, count: 50) + Array(40 + damaged ..< 45 + damaged))
            // Once back to the last good picture and once forward to the next, and the nearest ones a second time.
            #expect(starts < 2 * damaged + 100)
        }
    }

    @Test(.needs(.prores422)) func aBrokenDecoderIsNoDamage() async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 600)
        video.codec = .proRes422
        try await video.use { url in
            let source = try await Source(url: url)
            // Not even what was good before can be decoded now. It does not have to try everything to find out.
            try await damage(url, [0])
            try await damage(url, 200 ..< 590)
            let long = try await counted(source, 199 ..< 600)
            #expect(long.frames == nil)
            #expect(long.starts < 100)
            // Nor may it take the end for damaged.
            try await damage(url, 590 ..< 600)
            let end = try await counted(source, 590 ..< 600)
            #expect(end.frames == nil)
            #expect(end.starts < 100)
        }
    }

    /// While the Source is opened there is no picture yet that could show that it is the decoder.
    @Test func aDecoderTakenAwayWhileOpeningSaysNothingAboutTheVideo() async throws {
        let session = NSError(domain: NSOSStatusErrorDomain, code: Int(kVTInvalidSessionErr))
        let errors = [
            NSError(domain: AVFoundationErrorDomain, code: -11847), NSError(domain: AVFoundationErrorDomain, code: AVError.decoderTemporarilyUnavailable.rawValue),
            NSError(domain: AVFoundationErrorDomain, code: AVError.decodeFailed.rawValue, userInfo: [NSUnderlyingErrorKey: session]),
        ]
        try await TestVideo.constant((25, 1), timescale: 600, count: 10).use { url in
            for error in errors {
                await FrameSource.$onStart.withValue({ throw error }) {
                    await #expect("\(error)") { try await Source(url: url) } throws: { $0.isInterruption && !$0.isUnreadableFile }
                }
            }
            // For no known reason. That is no verdict either.
            await FrameSource.$onStart.withValue({ throw NSError(domain: AVFoundationErrorDomain, code: AVError.unknown.rawValue) }) {
                await #expect { try await Source(url: url) } throws: { !$0.isUnreadableFile }
            }
            _ = try await Source(url: url)
        }
    }

    @Test func noGoodPictureAtAll() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 100).use { url in
            try await damage(url, 0 ..< 100)
            await #expect { try await Source(url: url) } throws: { if case SourceError.notDecodable = $0 { true } else { false } }
        }
    }

    @Test func fewBuffersInFlight() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 300).use { url in
            var surfaces: Set<UInt32> = []
            for try await frame in try await Source(url: url).frames() {
                surfaces.insert(IOSurfaceGetID(try #require(CVPixelBufferGetIOSurface(frame.pixelBuffer)).takeUnretainedValue()))
            }
            print("buffers for 300 frames: \(surfaces.count)")
            #expect(surfaces.count <= 30)
        }
    }

    /// Motion JPEG can be decoded, but nothing in the file says how deep it is.
    @Test func aCodecOfUnknownDepthIsRefused() async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 5)
        video.codec = .jpeg
        try await video.use { url in
            await #expect { try await Source(url: url) } throws: { if case SourceError.unknownFormat(codec: "jpeg") = $0 { true } else { false } }
        }
    }

    @Test func anUnknownCodecIsRefused() async throws {
        try await TestVideo.constant((25, 1), timescale: 600, count: 10).use { url in
            var data = try Data(contentsOf: url)
            let name = try #require(data.range(of: Data("avc1".utf8), options: .backwards))
            data.replaceSubrange(name, with: Data("zzz9".utf8))
            try data.write(to: url)
            await #expect { try await Source(url: url) } throws: { if case SourceError.notDecodable = $0 { true } else { false } }
        }
    }

    @Test func notAVideo() async throws {
        try await withTemporaryFolder { folder in
            let url = folder.appendingPathComponent("text.mov")
            try Data("not a video".utf8).write(to: url)
            await #expect(throws: (any Error).self) { try await Source(url: url) }
        }
    }
}
