// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Foundation
import Synchronization
import Testing
@testable import ReframeCore

/// What a screen has seen, and when.
private struct Seen {
    var pictures: [(time: CFTimeInterval, frame: Int)] = []
    var frames: [Int] { pictures.map(\.frame) }

    /// How many frames the picture is behind a film that never stops, in the middle of the part. The clock of the sound may
    /// run a little faster or slower than that of the screen, but not by a whole frame.
    func delay(_ part: Range<Int>, _ rate: Double) -> Double {
        let delays = pictures.filter { part.contains($0.frame) }.map { ($0.time - pictures[0].time) * rate - Double($0.frame - pictures[0].frame) }.sorted()
        return delays.isEmpty ? .infinity : delays[delays.count / 2]
    }

    var longestPause: Double { zip(pictures, pictures.dropFirst()).map { $1.time - $0.time }.max() ?? 0 }
}

@MainActor private extension PreviewPlayer {
    /// Asks as often as a screen, and lets the body look every time.
    @discardableResult func watch(_ seconds: Double = 20, until isEnough: (Seen) -> Bool) async throws -> Seen {
        let start = CACurrentMediaTime()
        var seen = Seen()
        while CACurrentMediaTime() - start < seconds {
            let now = CACurrentMediaTime()
            if let picture = nextPicture(at: now) {
                #expect(NumberStrip.read(picture.buffer) == picture.frame)
                seen.pictures.append((now, picture.frame))
            }
            if isEnough(seen) { return seen }
            try await Task.sleep(for: .milliseconds(4))
        }
        Issue.record("stopped at \(frame), playing: \(isPlaying), waiting: \(isWaiting), broken: \(isBroken), seen \(seen.frames.suffix(5))")
        return seen
    }
}

private extension TestVideo {
    /// The whole pass is over, but the film is told so piece by piece.
    func growing(_ range: Range<Int>, _ body: @MainActor (Source, URL, PreviewFilm) async throws -> Void) async throws {
        try await use { url in
            let (source, folder) = (try await Source(url: url), url.deletingLastPathComponent().appendingPathComponent("proxy"))
            _ = try await ProxyPass(source, range: range, folder: folder).run()
            try await body(source, folder, PreviewFilm(source, range: range, done: min(300, range.count), proxy: folder))
        }
    }

    static func withSound(_ count: Int) -> TestVideo {
        var video = TestVideo.constant((30000, 1001), timescale: 90000, count: count)
        video.soundStart = 0
        return video
    }
}

extension FrameSourceTests {
    @Suite(.serialized, .timeLimit(.minutes(3)), .needs(.metal)) struct GrowingPreview {
        let rate = 30000.0 / 1001

        /// From one piece into the next and into a last one of five frames, without a stop, a jump or a wrong number.
        @Test func thePlayerGoesOnWhileTheFilmGrows() async throws {
            try await TestVideo.withSound(640).growing(20 ..< 625) { _, _, first in
                #expect(first.range == 20 ..< 320 && !first.isWhole)
                let player = PreviewPlayer(first, at: 265)
                try await player.watch { $0.frames.last == 265 }
                player.play()
                var isGrown = false
                let second = try await first.grown(to: 600)
                #expect(second.range == 20 ..< 620 && !second.isWhole)
                let seen = try await player.watch { seen in
                    if !isGrown, player.frame >= 280 {
                        player.grow(to: second)
                        isGrown = true
                    }
                    #expect(player.isPlaying && !player.isWaiting && player.frame == seen.frames.last ?? 265)
                    return player.frame >= 380
                }
                #expect(seen.frames == seen.frames.sorted() && Set(seen.frames).count == seen.frames.count)
                let delay = seen.delay(325 ..< 380, rate) - seen.delay(280 ..< 320, rate)
                print("behind the border \(delay) frames later, longest pause \(seen.longestPause) s")
                #expect(abs(delay) < 1.5)
                #expect(seen.longestPause < 0.4)

                player.show(560)
                try await player.watch { $0.frames.last == 560 }
                player.play()
                let whole = try await second.grown(to: 605)
                #expect(whole.isWhole && whole.range == 20 ..< 625)
                player.grow(to: whole)
                let end = try await player.watch { _ in !player.isPlaying }
                #expect(player.frame == 624 && !player.isWaiting && end.frames.contains { $0 >= 620 })
                // Everything is there now, so it begins at the start again.
                player.play()
                try await player.watch { $0.frames.last.map { $0 < 60 } ?? false }
                player.close()
            }
        }

        /// It has caught up with the pass: the last picture stays, and it goes on by itself.
        @Test func thePlayerWaits() async throws {
            try await TestVideo.withSound(640).growing(20 ..< 625) { _, _, first in
                let player = PreviewPlayer(first, at: 295)
                var calls = 0
                player.onWork = { calls += 1 }
                player.play()
                var seen = try await player.watch { _ in player.isWaiting && !player.isWorking }
                #expect(seen.frames.last == 319 && player.frame == 319 && player.isPlaying)
                calls = 0
                try await Task.sleep(for: .milliseconds(300))
                #expect(player.nextPicture(at: CACurrentMediaTime()) == nil && calls == 0 && player.isWaiting)

                let second = try await first.grown(to: 300 + 300)
                player.grow(to: second)
                #expect(calls > 0 && player.isWorking && !player.isWaiting && player.isPlaying)
                seen = try await player.watch { _ in player.frame >= 345 }
                #expect(seen.frames.first.map { (320 ... 322).contains($0) } == true && seen.frames == seen.frames.sorted(), "\(seen.frames)")

                // Whoever pauses while it waits does not want it to go on.
                player.show(610)
                player.play()
                try await player.watch { _ in player.isWaiting && !player.isWorking }
                player.pause()
                #expect(!player.isWaiting && !player.isPlaying)
                player.grow(to: try await second.grown(to: 605))
                try await Task.sleep(for: .milliseconds(200))
                #expect(player.frame == 619 && !player.isPlaying)
                // It stands on what was the last picture, and now there is one behind it.
                player.play()
                seen = try await player.watch { _ in !player.isPlaying }
                #expect(player.frame == 624 && seen.frames.allSatisfy { $0 >= 619 } && seen.frames.contains { $0 > 619 }, "\(seen.frames)")
                player.close()
            }
        }

        @Test func onTheLastPicture() async throws {
            try await TestVideo.constant((25, 1), timescale: 600, count: 620).growing(0 ..< 620) { _, _, first in
                let player = PreviewPlayer(first, at: 299)
                try await player.watch { $0.frames.last == 299 }
                // Nothing behind it yet: it waits instead of going back to the start.
                player.play()
                #expect(player.isWaiting && player.isPlaying && player.frame == 299)
                player.show(5000)
                #expect(!player.isWaiting && !player.isPlaying && player.frame == 299)
                let second = try await first.grown(to: 600)
                player.grow(to: second)
                #expect(player.frame == 299 && !player.isPlaying)
                // A shorter film, or one that comes late, changes nothing.
                player.grow(to: first)
                #expect(player.film.range == 0 ..< 600)
                player.play()
                var seen = try await player.watch { _ in player.frame >= 310 }
                #expect(seen.frames.allSatisfy { $0 >= 299 } && seen.frames == seen.frames.sorted(), "\(seen.frames)")
                // Frames of the new piece, and back.
                for frame in [599, 300, 299, 301, 0, 598] {
                    player.show(frame)
                    seen = try await player.watch { $0.frames.last == frame }
                }
                player.reload()
                #expect(player.film.range == 0 ..< 600 && player.frame == 598)
                try await player.watch { $0.frames.last == 598 }
                player.close()
            }
        }

        /// A finger takes a Shot while the video plays, and lets go before the Shot ends, again and again. The player does
        /// not notice. If its item is touched, even to set the same end again, it goes back a little and stops for a tenth
        /// of a second or more.
        @Test func aFingerTakesAShot() async throws {
            try await TestVideo.withSound(300).growing(0 ..< 300) { _, _, film in
                let player = PreviewPlayer(film, at: 60)
                try await player.watch { $0.frames.last == 60 }
                player.play()
                try await player.watch { _ in player.frame >= 80 }
                let deck = try #require(player.deck), jumps = Mutex(0)
                let observer = NotificationCenter.default.addObserver(forName: AVPlayerItem.timeJumpedNotification, object: deck.item, queue: nil) { _ in jumps.withLock { $0 += 1 } }
                defer { NotificationCenter.default.removeObserver(observer) }
                let lead = { () throws -> Double in
                    let clock = try #require(deck.item.timebase)
                    return clock.convertTime(.zero, to: CMClockGetHostTimeClock()).seconds
                }
                let before = try lead()
                var steps: [(frame: Int, shot: Range<Int>?)] = [(110, 70 ..< 290), (140, nil), (170, 100 ..< 280), (200, nil)]
                let seen = try await player.watch { _ in
                    if let step = steps.first, player.frame >= step.frame {
                        player.repeated = step.shot
                        steps.removeFirst()
                    }
                    return player.frame >= 240
                }
                #expect(player.deck === deck && !deck.item.forwardPlaybackEndTime.isValid && jumps.withLock { $0 } == 0)
                #expect(seen.frames == seen.frames.sorted() && Set(seen.frames).count == seen.frames.count, "\(seen.frames)")
                // Its clock has not stopped, and every picture has come as long after its time as before.
                let (late, delay) = (try lead() - before, seen.delay(205 ..< 240, rate) - seen.delay(80 ..< 110, rate))
                print("held and let go: clock \(late) s late, pictures \(delay) frames, longest pause \(seen.longestPause) s")
                #expect(abs(late) < 0.03 && abs(delay) < 1.5)
                player.close()
            }
        }

        /// Right after `play` a player has its rate, but its clock still stands. If a piece is finished then, the next deck has
        /// to wait for the clock, or it does not know when to start.
        @Test func thePieceComesRightAfterPlay() async throws {
            try await TestVideo.withSound(640).growing(20 ..< 625) { _, _, first in
                let second = try await first.grown(to: 600)
                for round in 0 ..< 5 {
                    let decks = [first, second].map { PreviewDeck($0) { _, _ in } }
                    for deck in decks {
                        // So that the second one needs no time to get ready.
                        while deck.item.status == .unknown || deck.player.status == .unknown { try await Task.sleep(for: .milliseconds(5)) }
                        await withCheckedContinuation { ready in deck.seek(to: deck === decks[0] ? 260 : 320) { ready.resume() } }
                        #expect(await deck.player.preroll(atRate: 1))
                    }
                    decks[0].player.play()
                    let clock = try #require(decks[0].item.timebase)
                    #expect(decks[0].player.rate == 1 && clock.rate == 0, "it was too late for this test")
                    let start = try #require(await decks[1].follow(decks[0]))
                    // The clock goes on as it began, so that is still the right moment later.
                    try await Task.sleep(for: .milliseconds(500))
                    let end = clock.convertTime(second.clock.time(of: 320), to: CMClockGetHostTimeClock()).seconds
                    print("round \(round): \(end - start) s off")
                    #expect(abs(end - start) < 0.01)
                    decks.forEach { $0.close() }
                }
            }
        }

        /// A Cut is found in front of the picture while a finger holds the Shot: the player goes back into it. What comes
        /// behind the Shot must not be heard until it is there.
        @Test func nothingIsHeardOnTheWayBack() async throws {
            try await TestVideo.withSound(640).growing(0 ..< 620) { _, _, first in
                let player = PreviewPlayer(first, at: 200)
                try await player.watch { $0.frames.last == 200 }
                player.play()
                try await player.watch { _ in player.frame >= 210 }
                let deck = try #require(player.deck)
                #expect(deck.player.rate == 1)
                player.repeated = 180 ..< 205
                #expect(deck.player.rate == 0 && player.isPlaying)
                try await player.watch { $0.frames.last.map { (185 ..< 205).contains($0) } ?? false }
                #expect(player.deck === deck && deck.player.rate == 1)

                // The same if the film grows by the frames that are to be repeated.
                player.repeated = 400 ..< 420
                try await player.watch { _ in player.frame >= 210 }
                player.grow(to: try await first.grown(to: 600))
                #expect(deck.player.rate == 0 && player.isPlaying)
                try await player.watch { $0.frames.last.map { (405 ..< 420).contains($0) } ?? false }
                player.close()
            }
        }

        /// The deck with the longer film is ready when a finger takes a Shot that ends before that is needed.
        @Test func aFingerTakesAShotBeforeThePieceEnds() async throws {
            try await TestVideo.withSound(640).growing(20 ..< 625) { _, _, first in
                let player = PreviewPlayer(first, at: 240)
                try await player.watch { $0.frames.last == 240 }
                player.play()
                let second = try await first.grown(to: 600)
                player.grow(to: second)
                try await player.watch { _ in player.frame >= 270 }
                let next = try #require(player.next)
                player.repeated = 230 ..< 315
                var seen = try await player.watch { _ in player.frame >= 280 }
                player.repeated = nil
                #expect(player.next === next)
                let after = try await player.watch { _ in player.frame >= 380 }
                seen.pictures += after.pictures
                #expect(player.deck === next && seen.frames == seen.frames.sorted(), "\(seen.frames)")
                print("into the next piece \(seen.delay(325 ..< 380, rate) - seen.delay(270 ..< 310, rate)) frames later")

                // This time the finger stays until the Shot ends, together with the piece. The other deck must not go on.
                player.show(560)
                try await player.watch { $0.frames.last == 560 }
                player.play()
                player.grow(to: try await second.grown(to: 605))
                try await player.watch { _ in player.frame >= 590 && player.next != nil }
                player.repeated = 580 ..< 620
                let isBack = { (seen: Seen) in zip(seen.frames, seen.frames.dropFirst()).contains { $0 > $1 } }
                seen = try await player.watch(until: isBack)
                #expect(seen.frames.allSatisfy { (580 ..< 620).contains($0) } && seen.frames.contains { $0 > 610 }, "\(seen.frames)")
                #expect(player.next == nil && player.isPlaying)
                player.repeated = nil
                seen = try await player.watch { _ in !player.isPlaying }
                #expect(seen.frames == seen.frames.sorted() && player.frame == 624, "\(seen.frames)")
                player.close()
            }
        }

        /// The open Shot is repeated or held by a finger while the film grows and the Shot with it.
        @Test func repeatingWhatGrows() async throws {
            try await TestVideo.withSound(640).growing(0 ..< 620) { _, _, first in
                let player = PreviewPlayer(first, at: 285)
                player.repeated = 270 ..< 300
                player.play()
                var rounds = 0
                let isBack = { (seen: Seen) in zip(seen.frames, seen.frames.dropFirst()).count(where: { $0 > $1 }) }
                try await player.watch { seen in
                    rounds = isBack(seen)
                    return rounds == 1 && player.frame > 275
                }
                let second = try await first.grown(to: 600)
                player.grow(to: second)
                player.repeated = 270 ..< 330
                var seen = try await player.watch { isBack($0) == 1 }
                #expect(seen.frames.allSatisfy { (270 ..< 330).contains($0) } && seen.frames.contains { $0 > 320 }, "\(seen.frames)")
                // Nothing is repeated any more: on into what was found meanwhile.
                player.repeated = nil
                seen = try await player.watch { _ in player.frame > 340 }
                #expect(seen.frames == seen.frames.sorted())

                // It waits, and a finger takes the Shot.
                player.show(590)
                player.play()
                try await player.watch { _ in player.isWaiting && !player.isWorking }
                player.repeated = 580 ..< 600
                #expect(!player.isWaiting && player.isPlaying)
                try await player.watch { isBack($0) == 1 }
                player.repeated = nil
                try await player.watch { _ in player.isWaiting }
                // A Shot of an earlier search that cannot be played yet is no reason to stop.
                player.repeated = 610 ..< 615
                #expect(player.isWaiting)
                player.grow(to: try await second.grown(to: 620))
                seen = try await player.watch { isBack($0) == 1 }
                #expect(seen.frames.allSatisfy { (610 ..< 615).contains($0) }, "\(seen.frames)")
                player.close()
            }
        }

        /// A device may have no decoder for a second player. The first one plays on, and the longer film is opened behind it.
        @Test func theNextOneFails() async throws {
            try await TestVideo.withSound(640).growing(20 ..< 625) { _, _, first in
                let player = PreviewPlayer(first, at: 240)
                try await player.watch { $0.frames.last == 240 }
                player.play()
                let second = try await first.grown(to: 600)
                player.grow(to: second)
                try await player.watch { _ in player.failNext() }
                #expect(player.isPlaying && !player.isBroken && player.frame < 320)
                let seen = try await player.watch { _ in
                    // It is not tried again with every picture.
                    #expect(player.frame >= 320 || !player.failNext())
                    return player.frame >= 340 || player.isBroken
                }
                print("without a second player: longest pause \(seen.longestPause) s")
                #expect(seen.frames == seen.frames.sorted() && seen.frames.contains { $0 < 320 } && player.isPlaying && !player.isBroken, "\(seen.frames)")

                // At the end of the next piece it is.
                player.show(500)
                player.play()
                player.grow(to: try await second.grown(to: 605))
                try await player.watch { _ in player.failNext() }
                try await player.watch { _ in !player.isPlaying }
                #expect(player.frame == 624 && !player.isBroken)
                player.close()
            }
        }

        /// The system stops the player for a call or when the headphones are pulled out. Also while the next one is ready.
        @Test func somebodyElseStopsThePlayer() async throws {
            try await TestVideo.constant((25, 1), timescale: 600, count: 620).growing(0 ..< 620) { _, _, first in
                let player = PreviewPlayer(first, at: 230)
                player.play()
                player.grow(to: try await first.grown(to: 600))
                try await player.watch { _ in player.frame >= 240 }
                player.stopFromOutside()
                try await player.watch { _ in !player.isPlaying && !player.isWorking }
                let frame = player.frame
                #expect((240 ..< 300).contains(frame))
                try await Task.sleep(for: .milliseconds(3000))
                #expect(player.frame == frame && !player.isWaiting && player.nextPicture(at: CACurrentMediaTime()) == nil)
                player.play()
                try await player.watch { _ in player.frame >= 310 }
                player.close()
            }
        }

        @Test func aFilmShorterThanAPiece() async throws {
            try await TestVideo.constant((25, 1), timescale: 600, count: 40).growing(0 ..< 40) { source, proxy, film in
                #expect(film.isWhole && film.range == 0 ..< 40)
                let player = PreviewPlayer(film, at: 30)
                player.play()
                try await player.watch { _ in !player.isPlaying }
                #expect(player.frame == 39 && !player.isWaiting)
                player.close()
                // A piece that is not finished does not count, and without one there is no film.
                await #expect(throws: (any Error).self) { try await PreviewFilm(source, range: 0 ..< 40, done: 39, proxy: proxy) }
            }
        }

        /// The sound of a film that has grown is that of one made at once: nothing twice, nothing missing where a piece
        /// begins. Here it ends before the pictures do.
        @Test(arguments: [false, true]) func theSoundOfAGrownFilm(_ isAAC: Bool) async throws {
            try await withTemporaryFolder { folder in
                let (url, proxy) = (folder.appendingPathComponent("original.mov"), folder.appendingPathComponent("proxy"))
                // The second piece begins at 14 s.
                let click = { (time: Double, _: Int) in time > 13.985 && time < 13.995 || abs(time - 14.2) < 0.005 || abs(time - 4) < 0.005 ? 0.9 : 0 }
                let recipe = TestFilm(video: .constant((25, 1), timescale: 600, count: 380), sounds: [.init(start: 0, end: 14.5, isAAC: isAAC, value: click)])
                try await recipe.write(to: url) { _, picture in picture.fill(100, 128, 128) }
                let source = try await Source(url: url), range = 50 ..< 375
                _ = try await ProxyPass(source, range: range, folder: proxy).run()
                let whole = try await PreviewFilm(source, range: range, proxy: proxy)
                var film = try await PreviewFilm(source, range: range, done: 300, proxy: proxy)
                #expect(try await Heard(film.asset).clicks.count == 2)
                film = try await film.grown(to: 325)
                let (clicks, expected) = (try await Heard(film.asset).clicks, try await Heard(whole.asset).clicks)
                #expect(clicks.count == 3 && clicks == expected, "\(clicks) \(expected)")
                #expect(film.asset.duration == whole.asset.duration && film.isWhole && film.asset.tracks.count == 2)

                // Over the end of the sound and the end of a piece the pictures go on.
                let player = await PreviewPlayer(try PreviewFilm(source, range: range, done: 300, proxy: proxy), at: 330)
                let grown = film
                try await Task { @MainActor in
                    player.play()
                    player.grow(to: grown)
                    var frames: [Int] = []
                    let start = ContinuousClock.now
                    while player.isPlaying, ContinuousClock.now - start < .seconds(20) {
                        if let picture = player.nextPicture(at: CACurrentMediaTime()) { frames.append(picture.frame) }
                        try await Task.sleep(for: .milliseconds(4))
                    }
                    #expect(player.frame == 374 && !player.isPlaying && frames == frames.sorted() && frames.contains { $0 > 365 })
                    player.close()
                }.value
            }
        }
    }
}
