// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// A film in a player of its own, with the output that hands out its pictures. A film cannot get longer while it plays,
/// so a `PreviewPlayer` goes on with another deck.
@MainActor final class PreviewDeck {
    enum Event { case ended, stopped, failed }

    let film: PreviewFilm
    let player: AVPlayer
    let item: AVPlayerItem
    private let output: AVPlayerItemVideoOutput
    private var observers: [any NSObjectProtocol] = []
    private var status: NSKeyValueObservation?
    private(set) var isClosed = false

    /// - Parameter report: is not called any more after `close`.
    init(_ film: PreviewFilm, report: @escaping @MainActor (PreviewDeck, Event) -> Void) {
        self.film = film
        item = AVPlayerItem(asset: film.asset)
        var attributes: [String: any Sendable] = [
            kCVPixelBufferPixelFormatTypeKey as String: film.facts.pixelFormat,
            kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [String: any Sendable](),
        ]
        if film.facts.isHDR {
            // Without this the system may turn it into something narrower.
            attributes[AVVideoAllowWideColorKey] = true
            output = AVPlayerItemVideoOutput(outputSettings: attributes)
        } else {
            output = AVPlayerItemVideoOutput(pixelBufferAttributes: attributes)
        }
        item.add(output)
        player = AVPlayer(playerItem: item)
        // Everything is on the disk.
        player.automaticallyWaitsToMinimizeStalling = false

        let report: @MainActor (Event) -> Void = { [weak self] event in
            guard let self, !isClosed else { return }
            report(self, event)
        }
        let on = { (name: Notification.Name, object: AnyObject, event: Event) in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { _ in MainActor.assumeIsolated { report(event) } }
        }
        observers = [
            on(AVPlayerItem.didPlayToEndTimeNotification, item, .ended),
            on(AVPlayerItem.failedToPlayToEndTimeNotification, item, .failed),
            on(AVPlayer.rateDidChangeNotification, player, .stopped),
        ]
        status = item.observe(\.status) { item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in report(.failed) }
        }
    }

    /// Nothing is played or handed out any more.
    func close() {
        isClosed = true
        observers.forEach(NotificationCenter.default.removeObserver)
        (observers, status) = ([], nil)
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    var error: (any Error)? { item.error }

    /// Whether it is this frame's turn, or a later one's, at this time of the screen.
    func hasReached(_ frame: Int, at time: CFTimeInterval) -> Bool {
        let now = output.itemTime(forHostTime: time)
        return now.isNumeric && now >= film.clock.time(of: frame)
    }

    func seek(to frame: Int, done: @escaping @MainActor () -> Void) {
        player.seek(to: film.clock.middle(of: frame), toleranceBefore: .zero, toleranceAfter: .zero) { _ in Task { @MainActor in done() } }
    }

    /// The picture that is seen at this time of the screen, if it is a new one.
    func picture(at time: CFTimeInterval) -> PreviewPicture? {
        var start = CMTime.invalid
        let now = output.itemTime(forHostTime: time)
        guard output.hasNewPixelBuffer(forItemTime: now), let buffer = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: &start), start.isValid
        else { return nil }
        return PreviewPicture(frame: film.clock.frame(at: start), buffer: buffer)
    }

    /// Goes on where another deck, which is playing, ends: picture and sound start at the moment the other one gets there.
    /// - Returns: when that is, by the clock of the screen. Nil if it is too late, or the film cannot be played.
    func follow(_ deck: PreviewDeck) async -> CFTimeInterval? {
        let start = film.clock.time(of: deck.film.range.upperBound)
        while item.status == .unknown || player.status == .unknown {
            guard !isClosed, (try? await Task.sleep(for: .milliseconds(5))) != nil else { return nil }
        }
        guard !isClosed, !deck.isClosed, item.status == .readyToPlay, player.status == .readyToPlay,
              await player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero), !isClosed, player.status == .readyToPlay,
              await player.preroll(atRate: 1) else { return nil }
        // Right after `play` the other one has its rate, but its clock still stands. Nobody can say then when it gets there.
        while !isClosed, !deck.isClosed, deck.player.rate == 1, deck.item.timebase?.rate == 0 {
            guard (try? await Task.sleep(for: .milliseconds(5))) != nil else { return nil }
        }
        guard !isClosed, !deck.isClosed, deck.player.rate == 1, let clock = deck.item.timebase else { return nil }
        let host = CMClockGetHostTimeClock(), moment = clock.convertTime(start, to: host)
        guard moment.isValid, (moment - host.time).seconds > 0.02 else { return nil }
        player.setRate(1, time: start, atHostTime: moment)
        return moment.seconds
    }
}
