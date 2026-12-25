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
@MainActor @Observable public final class PreviewPlayer {
    @ObservationIgnored public let film: PreviewFilm
    /// The frame that is asked for, while playing the last one that was handed out.
    public private(set) var frame: Int
    public private(set) var isPlaying = false
    /// The film cannot be played on this device any more. `reload` tries again.
    public private(set) var isBroken = false
    /// Played again and again. Without it the film runs to the end and stops there.
    public var repeated: Range<Int>? {
        didSet {
            guard repeated != oldValue else { return }
            limit()
            guard isPlaying, let repeated, !repeated.contains(frame) else { return }
            frame = repeated.lowerBound
            ask()
        }
    }
    /// Called when `nextPicture` has something to do again.
    @ObservationIgnored public var onWork: () -> Void = {}

    @ObservationIgnored private var player = AVPlayer()
    @ObservationIgnored private var output: AVPlayerItemVideoOutput?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var status: NSKeyValueObservation?
    /// Only one seek at a time, or the player never gets to show a picture while a finger moves.
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var isAsked = false
    /// The number of the item. What an older one still reports does not count.
    @ObservationIgnored private var generation = 0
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
        let item = AVPlayerItem(asset: film.asset)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [String: any Sendable](),
        ])
        item.add(output)
        (player, self.output) = (AVPlayer(playerItem: item), output)
        // Everything is on the disk.
        player.automaticallyWaitsToMinimizeStalling = false
        observe(item)
        limit()
        ask()
    }

    /// Nothing is played or handed out any more.
    public func close() {
        generation += 1
        observers.forEach(NotificationCenter.default.removeObserver)
        (observers, status, output) = ([], nil, nil)
        player.pause()
        player.replaceCurrentItem(with: nil)
        (isPlaying, isSeeking, isAsked, last) = (false, false, false, nil)
    }

    /// Stops and shows this frame, or the nearest one of the Range. While a finger moves every call replaces the wish
    /// before it.
    public func show(_ wish: Int) {
        pause()
        let wish = film.range.clamp(wish)
        guard wish != frame else { return }
        frame = wish
        ask()
    }

    /// Plays from the frame that is shown. From the start if that is the last one, or not one of the repeated frames.
    public func play() {
        guard !isPlaying, output != nil else { return }
        let bounds = repeated ?? film.range
        isPlaying = true
        if frame == bounds.upperBound - 1 && bounds.count > 1 || !bounds.contains(frame) {
            frame = bounds.lowerBound
            isAsked = true
        } else if last != frame {
            isAsked = true
        }
        go()
    }

    public func pause() {
        guard isPlaying else { return }
        isPlaying = false
        player.pause()
        // The clock is a little ahead of the picture that is seen. The film stays on that one.
        ask()
    }

    /// Whether `nextPicture` may have something new soon. Nobody has to ask before `onWork` otherwise.
    public var isWorking: Bool { output != nil && !isBroken && (isPlaying || isSeeking || last != frame && patience > 0) }

    /// The picture that belongs on the screen, if it is another than before.
    /// - Parameter time: when it will be seen, by the clock of the screen.
    public func nextPicture(at time: CFTimeInterval) -> PreviewPicture? {
        guard let output else { return nil }
        if !isPlaying && !isSeeking && last != frame { patience -= 1 }
        let now = output.itemTime(forHostTime: time)
        var start = CMTime.invalid
        guard output.hasNewPixelBuffer(forItemTime: now), let buffer = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: &start), start.isValid
        else { return nil }
        let number = film.clock.frame(at: start)
        if isPlaying {
            // The first picture behind the end may come before the player stops or goes back.
            guard (repeated ?? film.range).contains(number) else { return nil }
            if !isSeeking { frame = number }
        }
        last = number
        return PreviewPicture(frame: number, buffer: buffer)
    }

    // MARK: The player

    private func ask() {
        isAsked = true
        go()
    }

    private func go() {
        guard !isSeeking, output != nil else { return }
        if isAsked {
            (isAsked, isSeeking) = (false, true)
            // About two seconds of a screen. A picture that does not come must not keep it awake.
            patience = 200
            let generation = generation
            player.seek(to: film.clock.middle(of: frame), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.generation == generation else { return }
                    self.isSeeking = false
                    self.go()
                }
            }
        } else if isPlaying {
            player.play()
        }
        onWork()
    }

    /// The end of the last repeated frame. The first frame behind it is not to be seen.
    private func limit() {
        guard let item = player.currentItem else { return }
        item.forwardPlaybackEndTime = repeated.map { film.clock.time(of: $0.upperBound) } ?? .invalid
    }

    private func ended() {
        guard isPlaying, !isSeeking else { return }
        if let repeated {
            frame = repeated.lowerBound
            ask()
        } else {
            isPlaying = false
            show(film.range.upperBound - 1)
            onWork()
        }
    }

    private func observe(_ item: AVPlayerItem) {
        let generation = generation
        let on = { [weak self] (name: Notification.Name, object: AnyObject, body: @escaping @MainActor (PreviewPlayer) -> Void) in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { _ in
                MainActor.assumeIsolated { if let self, self.generation == generation { body(self) } }
            }
        }
        observers = [
            on(AVPlayerItem.didPlayToEndTimeNotification, item) { $0.ended() },
            on(AVPlayerItem.failedToPlayToEndTimeNotification, item) { $0.fail() },
            on(AVPlayer.rateDidChangeNotification, player) { $0.rateChanged() },
        ]
        status = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in if let self, self.generation == generation { self.fail() } }
        }
    }

    /// Somebody else stopped the player: a call, the headphones that were pulled out.
    private func rateChanged() {
        guard isPlaying, !isSeeking, player.rate == 0, player.currentTime() < film.clock.middle(of: (repeated ?? film.range).upperBound - 1) else { return }
        pause()
    }

    private func fail() {
        previewLogger.error("the film stopped: \(self.player.currentItem?.error?.logText ?? "-", privacy: .public)")
        close()
        isBroken = true
        onWork()
    }
}

extension Range<Int> {
    fileprivate func clamp(_ value: Int) -> Int { Swift.min(Swift.max(value, lowerBound), upperBound - 1) }
}
