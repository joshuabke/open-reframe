// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Observation

/// A picture of the Proxy with its place on the Timeline.
public struct PreviewPicture: @unchecked Sendable {
    public let frame: Int
    /// Nobody writes into it.
    let buffer: CVPixelBuffer
}

/// Plays a `PreviewFilm` or shows one frame of it. It hands out every picture together with its frame number. Whoever
/// draws takes the Crop from that number, so the two cannot be a frame apart.
///
/// The film may get longer at any time. If the end of what is there comes close while it plays, a second player gets
/// ready with the longer film and takes over exactly where the first one ends.
@MainActor @Observable public final class PreviewPlayer {
    /// The last one it got.
    @ObservationIgnored public private(set) var film: PreviewFilm
    /// The frame that is asked for, while playing the last one that was handed out.
    public private(set) var frame: Int
    /// Also true while it is waiting: it goes on by itself.
    public private(set) var isPlaying = false
    /// It has played everything that is there, and the film is not whole yet. The last picture stays until `grow`.
    public private(set) var isWaiting = false
    /// The film cannot be played on this device any more. `reload` tries again.
    public private(set) var isBroken = false
    /// Played again and again, as far as the film has it. Without it the film runs to the end and stops there.
    ///
    /// A player that is running does not notice that this changes, unless it is outside. Every change of its item, also of
    /// the time where it ends, throws away what it has decoded ahead, and that is seen and heard. So `nextPicture` looks
    /// for the end.
    public var repeated: Range<Int>? {
        didSet {
            guard repeated != oldValue else { return }
            guard isPlaying, let loop, isWaiting || !loop.contains(frame) else { return prepare() }
            isWaiting = false
            frame = loop.lowerBound
            ask()
        }
    }
    /// Called when `nextPicture` has something to do again.
    @ObservationIgnored public var onWork: () -> Void = {}

    @ObservationIgnored private(set) var deck: PreviewDeck?
    /// Has a longer film and starts where `deck` ends.
    @ObservationIgnored private(set) var next: PreviewDeck?
    /// When it does, by the clock of the screen. Nil until it is ready.
    @ObservationIgnored private var nextStart: CFTimeInterval?
    /// While this one plays no other gets ready: that has failed once.
    @ObservationIgnored private weak var alone: PreviewDeck?
    /// The one before, until its last sound is heard.
    @ObservationIgnored private var previous: PreviewDeck?
    /// Only one seek at a time, or the player never gets to show a picture while a finger moves.
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var isAsked = false
    @ObservationIgnored private var last: Int?
    @ObservationIgnored private var patience = 0

    public init(_ film: PreviewFilm, at frame: Int? = nil) {
        self.film = film
        self.frame = film.range.clamp(frame ?? film.range.lowerBound)
        reload()
    }

    /// Starts anew where it was. After the app was in the background and after the system lost its media services the
    /// old player may never hand out a picture again.
    public func reload() {
        close()
        isBroken = false
        deck = open()
        ask()
    }

    /// Nothing is played or handed out any more.
    public func close() {
        for deck in [deck, next, previous] { deck?.close() }
        (deck, next, nextStart, previous) = (nil, nil, nil, nil)
        (isPlaying, isWaiting, isSeeking, isAsked, last) = (false, false, false, false, nil)
    }

    /// The pass has finished more pieces. What is shown or played goes on, and if it was waiting for this, it plays.
    /// - Parameter film: the one from before, `grown`. A shorter one changes nothing.
    public func grow(to film: PreviewFilm) {
        let old = self.film.range
        guard film.range.lowerBound == old.lowerBound, film.range.upperBound > old.upperBound else { return }
        self.film = film
        if isWaiting {
            isWaiting = false
            frame = old.upperBound
        } else if !isPlaying || bounds.contains(frame) {
            return prepare()
        }
        if !bounds.contains(frame) { frame = bounds.lowerBound }
        ask()
    }

    /// Stops and shows this frame, or the nearest one that is there. While a finger moves every call replaces the wish
    /// before it.
    public func show(_ wish: Int) {
        pause()
        let wish = film.range.clamp(wish)
        guard wish != frame else { return }
        frame = wish
        ask()
    }

    /// Plays from the frame that is shown. From the start if that is the last one, or not one of the repeated frames. If
    /// it is only the last one so far, it waits for the next.
    public func play() {
        guard !isPlaying, deck != nil else { return }
        let bounds = bounds
        isPlaying = true
        if !bounds.contains(frame) || frame == bounds.upperBound - 1 && bounds.count > 1 && (loop != nil || film.isWhole) {
            frame = bounds.lowerBound
            isAsked = true
        } else if frame == film.range.upperBound - 1, loop == nil, !film.isWhole {
            isWaiting = true
            isAsked = last != frame
        } else if last != frame || isBehind {
            isAsked = true
        }
        go()
    }

    public func pause() {
        guard isPlaying else { return }
        (isPlaying, isWaiting) = (false, false)
        deck?.player.pause()
        dropNext()
        dropPrevious()
        // The clock is a little ahead of the picture that is seen. The film stays on that one.
        ask()
    }

    /// Whether `nextPicture` may have something new soon. Nobody has to ask before `onWork` otherwise.
    public var isWorking: Bool {
        deck != nil && !isBroken && (isPlaying && !isWaiting || isSeeking || last != frame && patience > 0)
    }

    /// The picture that belongs on the screen, if it is another than before.
    /// - Parameter time: when it will be seen, by the clock of the screen.
    public func nextPicture(at time: CFTimeInterval) -> PreviewPicture? {
        if isPlaying, !isWaiting, !isSeeking, let loop, deck?.hasReached(loop.upperBound, at: time) == true { goBack(to: loop) }
        if let nextStart, time >= nextStart { change() }
        guard let deck else { return nil }
        let isMoving = isPlaying && !isWaiting
        if !isMoving && !isSeeking && last != frame { patience -= 1 }
        guard let picture = deck.picture(at: time) else { return nil }
        if isMoving {
            // Those behind the end may still come while the player goes back.
            guard bounds.contains(picture.frame) else { return nil }
            if !isSeeking {
                frame = picture.frame
                prepare()
            }
        }
        last = picture.frame
        return picture
    }

    // MARK: How far it goes

    /// What is repeated of the frames that are there.
    private var loop: Range<Int>? {
        let part = repeated?.clamped(to: film.range)
        return part?.isEmpty == false ? part : nil
    }

    private var bounds: Range<Int> { loop ?? film.range }
    /// It plays up to here.
    private var goal: Int { bounds.upperBound }
    /// The deck has frames up to here.
    private var end: Int { deck?.film.range.upperBound ?? film.range.upperBound }

    /// The end of the deck is close, and the film goes on behind it. Three seconds are enough to get another one ready.
    private var isBehind: Bool { goal > end && Double(end - frame) < 3 * film.clock.rate.framesPerSecond }

    private func goBack(to loop: Range<Int>) {
        // Or what follows is heard until the first frame is found.
        deck?.player.pause()
        frame = loop.lowerBound
        ask()
    }

    // MARK: The decks

    private func open() -> PreviewDeck {
        PreviewDeck(film) { [weak self] deck, event in self?.handle(event, of: deck) }
    }

    private func dropNext() {
        next?.close()
        (next, nextStart) = (nil, nil)
    }

    private func dropPrevious() {
        previous?.close()
        previous = nil
    }

    private func ask() {
        isAsked = true
        go()
    }

    private func go() {
        guard !isSeeking, deck != nil else { return }
        if isAsked {
            (isAsked, isSeeking) = (false, true)
            // About two seconds of a screen. A picture that does not come must not keep it awake.
            patience = 200
            dropPrevious()
            if frame >= end || isPlaying && isBehind {
                // Nothing is heard now, so another deck may simply take its place.
                deck?.close()
                (deck, next, nextStart) = (next ?? open(), nil, nil)
            } else {
                dropNext()
            }
            let deck = deck
            deck?.seek(to: frame) { [weak self] in
                guard let self, self.deck === deck else { return }
                isSeeking = false
                go()
            }
        } else if isPlaying, !isWaiting {
            deck?.player.play()
        }
        onWork()
    }

    /// Gets the next deck ready in time.
    private func prepare() {
        guard isPlaying, !isWaiting, !isSeeking, isBehind, next == nil, let deck, deck !== alone else { return }
        let next = open()
        self.next = next
        Task {
            let start = await next.follow(deck)
            // Without a start it takes over when the first one has ended, a moment later.
            if self.next === next { nextStart = start }
        }
    }

    /// The next deck is playing now. The one before still has a moment of sound.
    private func change() {
        dropPrevious()
        (previous, deck, next, nextStart) = (deck, next, nil, nil)
    }

    private func handle(_ event: PreviewDeck.Event, of deck: PreviewDeck) {
        if deck === previous, event != .stopped { return dropPrevious() }
        // The device may have no decoder left for a second one. When the first one has ended there is one again.
        if event == .failed, deck === next {
            previewLogger.error("nobody goes on for the player: \(deck.error?.logText ?? "-", privacy: .public)")
            alone = self.deck
            return dropNext()
        }
        if event == .failed { return fail(deck) }
        guard deck === self.deck, isPlaying, !isWaiting, !isSeeking else { return }
        if event == .ended { return ended() }
        // At the end of the film it stops as well, and that is reported right after this. The time does not tell the two
        // apart: on a slow machine it can be zero at that moment. If nothing follows, somebody else has stopped the player:
        // a call, the headphones that were pulled out.
        guard deck.player.rate == 0 else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            if deck === self.deck, isPlaying, !isWaiting, !isSeeking, deck.player.rate == 0 { pause() }
        }
    }

    /// For tests: as if the device could not play the next one. False if there is none.
    func failNext() -> Bool {
        guard let next else { return false }
        handle(.failed, of: next)
        return true
    }

    /// For tests: as the system does it.
    func stopFromOutside() { deck?.player.pause() }

    private func ended() {
        if nextStart != nil, goal > end {
            change()
            dropPrevious()
        } else if goal > end {
            frame = end
            ask()
        } else if let loop {
            goBack(to: loop)
        } else if film.isWhole {
            isPlaying = false
            show(film.range.upperBound - 1)
            onWork()
        } else {
            isWaiting = true
            frame = film.range.upperBound - 1
            if last != frame { ask() }
            onWork()
        }
    }

    private func fail(_ deck: PreviewDeck) {
        previewLogger.error("the film stopped: \(deck.error?.logText ?? "-", privacy: .public)")
        close()
        isBroken = true
        onWork()
    }
}

extension Range<Int> {
    fileprivate func clamp(_ value: Int) -> Int { Swift.min(Swift.max(value, lowerBound), upperBound - 1) }
}
