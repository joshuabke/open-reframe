// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import ReframeCore
import SwiftUI

/// Shows and plays the Source while a part is picked. There is no Proxy yet.
@MainActor @Observable
final class PartPlayer {
    let player: AVPlayer
    private(set) var frame: Int
    private(set) var isPlaying = false

    private let timeline: ReframeCore.Timeline
    private var wanted: Int?
    private var isSeeking = false
    private var observer: Any?

    init(_ source: Source, frame: Int) {
        (self.frame, timeline) = (frame, source.timeline)
        player = AVPlayer(playerItem: AVPlayerItem(asset: source.asset))
        // It also reports when playing starts or stops, at the end too.
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.played(to: time) }
        }
        show(frame)
    }

    func stop() {
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
    }

    /// A finger is faster than the decoder: while it seeks, only the last wish is kept.
    func show(_ frame: Int) {
        player.pause()
        (self.frame, wanted, isPlaying) = (frame, frame, false)
        seek()
    }

    func toggle(in range: Range<Int>) {
        if isPlaying { return player.pause() }
        // From the beginning, unless it was stopped somewhere in the part.
        let isInside = range.dropLast().contains(frame)
        player.currentItem?.forwardPlaybackEndTime = timeline.time(of: range.upperBound)
        Task {
            if !isInside {
                frame = range.lowerBound
                await player.seek(to: timeline.time(of: range.lowerBound), toleranceBefore: .zero, toleranceAfter: .zero)
            }
            player.play()
            isPlaying = true
        }
    }

    private func seek() {
        guard !isSeeking, let frame = wanted else { return }
        (wanted, isSeeking) = (nil, true)
        Task {
            await player.seek(to: timeline.time(of: frame), toleranceBefore: .zero, toleranceAfter: .zero)
            isSeeking = false
            seek()
        }
    }

    private func played(to time: CMTime) {
        guard isPlaying else { return }
        frame = max(0, Int((time - timeline.time(of: 0)).seconds * timeline.rate.framesPerSecond))
        isPlaying = player.rate != 0
    }
}

struct PlayerPicture: UIViewRepresentable {
    let player: AVPlayer

    final class Layered: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Layered {
        let view = Layered()
        (view.layer as? AVPlayerLayer)?.player = player
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: Layered, context: Context) {}
}
