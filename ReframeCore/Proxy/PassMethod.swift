// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreVideo
import Synchronization

/// How a pass works. The app always takes it as it is; for measuring it can be compared with less.
@_spi(Measuring) public struct PassMethod: Sendable {
    /// So many frames are drawn while the next one is decoded. A decoded frame of 5760 x 4320 in 10 bit takes 75 MB.
    public var framesInFlight = 3
    /// See `PictureDrawing`.
    public var isQuick = true
    /// Without it only the first frame of every piece is encoded: how fast the search for Cuts would be alone.
    public var writesFilms = true
    public var times: PassTimes?
    /// Done with every drawn picture before it is encoded, for work that a pass no longer does.
    public var extra: (@Sendable (CVPixelBuffer) throws -> Void)?

    public init() {}

    /// Every step waits for the one before, and nothing is halved: how it was until December 2026.
    public static var oneByOne: PassMethod {
        var method = PassMethod()
        (method.framesInFlight, method.isQuick) = (1, false)
        return method
    }
}

/// Where the time of a pass goes, for measuring. The steps overlap, so their sum may be more than the whole.
@_spi(Measuring) public final class PassTimes: Sendable {
    public enum Step: CaseIterable, Sendable {
        /// Waiting for the decoder.
        case decoding
        /// Waiting for the GPU.
        case drawing
        /// What the GPU says it worked.
        case gpu
        /// Reading the small picture for the search for Cuts.
        case shrinking
        /// Handing over to the encoder, and waiting until it takes the next frame.
        case encoding
        /// Beginning and finishing the films of the pieces.
        case changing
    }

    private let seconds = Mutex<[Step: Double]>([:])

    public init() {}

    public subscript(step: Step) -> Double { seconds.withLock { $0[step] ?? 0 } }

    func add(_ step: Step, _ more: Double) { seconds.withLock { $0[step, default: 0] += more } }

    /// Adds the time since `start` and begins anew.
    func add(_ step: Step, since start: inout ContinuousClock.Instant) {
        let now = ContinuousClock.now
        add(step, (now - start) / .seconds(1))
        start = now
    }
}
