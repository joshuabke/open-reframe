// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Synchronization

/// Where the time of a pass goes, for measuring. The steps overlap, so their sum may be more than the whole.
@_spi(Measuring) public final class PassTimes: Sendable {
    public enum Step: CaseIterable, Sendable {
        /// Waiting for the decoder.
        case decoding
        /// Waiting for the GPU.
        case drawing
        /// What the GPU says it worked.
        case gpu
        /// The small picture for the search for Cuts.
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
