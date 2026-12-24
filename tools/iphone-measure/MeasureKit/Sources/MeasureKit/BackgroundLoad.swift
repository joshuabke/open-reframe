// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Synchronization

/// Decodes, encodes and draws at the same time, each on its own, and counts which of them goes on when the app leaves
/// the screen. Drawing may stop there while the coders go on, so none of them waits for another.
public final class BackgroundLoad: Sendable {
    public enum Ending: Sendable { case completed, returned, neverLeft, expired }

    enum Part: String, CaseIterable { case decode = "Dekodieren", encode = "Kodieren", metal = "Metal" }

    struct Tally {
        var foreground = 0
        var background = 0
        /// Number of the last picture that was finished in the background, and when.
        var lastInBackground: (frame: Int, second: Double)?
        var failures = 0
        var firstFailure: String?
        var frames: Int { foreground + background }
    }

    private struct State {
        var tallies: [Part: Tally] = [:]
        var foregroundSeconds = 0.0
        /// Without the time in which the app was suspended.
        var backgroundSeconds = 0.0
        var longestGap = 0.0
        var lastTick = ContinuousClock.now
    }

    /// Only read after they are drawn.
    private struct Pictures: @unchecked Sendable { let buffers: [CVPixelBuffer] }

    private let clip: URL
    private let pictures: Pictures
    private let phase: AppPhase
    private let state = Mutex(State())

    /// Makes the test video and the pictures to encode. Done before the button can be tapped, because the user leaves
    /// the app right after it.
    public init(workDirectory: URL, phase: AppPhase, frames: Int = 300) async throws {
        self.phase = phase
        clip = workDirectory.appending(path: "background.mov")
        try await makeClip(.long, frames: frames, at: clip)
        let drawing = try Drawing(), pool = try makePool(.long)
        pictures = Pictures(buffers: try (0..<4).map {
            let buffer = try makeBuffer(pool)
            try drawing.drawTestPicture($0, into: buffer)
            return buffer
        })
    }

    /// Runs until the app was in the background for `seconds`, came back, never left, or the system ended the task.
    public func run(
        seconds: Double, waitToLeave: Double = 120, expired: @escaping @Sendable () -> Bool,
        onTick: @escaping @Sendable (_ backgroundSeconds: Double) -> Void
    ) async -> Ending {
        state.withLock { $0 = State() }
        defer { try? FileManager.default.removeItem(at: clip) }
        return await withTaskGroup(of: Ending?.self) { group in
            group.addTask { await self.keepGoing(.decode) { try await self.decodeOnce() } }
            group.addTask { await self.keepGoing(.encode) { try await self.encodeOnce() } }
            group.addTask { await self.keepGoing(.metal) { try await self.draw() } }
            group.addTask(priority: .high) {
                let watch = Stopwatch()
                while true {
                    try? await Task.sleep(for: .milliseconds(500))
                    let inBackground = self.phase.isInBackground
                    let background = self.tick(inBackground: inBackground)
                    onTick(background)
                    if expired() { return .expired }
                    if background >= seconds { return .completed }
                    if !inBackground && background > 0 { return .returned }
                    if !inBackground && watch.seconds > waitToLeave { return .neverLeft }
                }
            }
            var ending = Ending.completed
            for await result in group {
                if let result {
                    ending = result
                    group.cancelAll()
                }
            }
            return ending
        }
    }

    /// Adds the time since the last tick to where the app is now. A long gap means that it was suspended, or that nothing got a turn.
    private func tick(inBackground: Bool) -> Double {
        state.withLock {
            let now = ContinuousClock.now
            let passed = (now - $0.lastTick) / .seconds(1)
            $0.lastTick = now
            $0.longestGap = max($0.longestGap, passed)
            if inBackground { $0.backgroundSeconds += min(passed, 2) } else { $0.foregroundSeconds += min(passed, 2) }
            return $0.backgroundSeconds
        }
    }

    /// Repeats the work. After a failure it tries again every second, to see whether it only stumbled.
    private func keepGoing(_ part: Part, _ work: () async throws -> Void) async -> Ending? {
        while !Task.isCancelled {
            do { try await work() } catch {
                if Task.isCancelled { break }
                recordFailure(part, error)
                try? await Task.sleep(for: .seconds(1))
            }
        }
        return nil
    }

    func recordFailure(_ part: Part, _ error: any Error) {
        let inBackground = phase.isInBackground
        state.withLock {
            let place = inBackground
                ? "im Hintergrund nach \(number($0.backgroundSeconds)) s" : "im Vordergrund"
            let frames = $0.tallies[part]?.frames ?? 0
            $0.tallies[part, default: Tally()].failures += 1
            if $0.tallies[part]?.firstFailure == nil {
                let cause = (error as? StoppedError)?.underlying ?? error
                $0.tallies[part]?.firstFailure = "nach Bild \(frames), \(place): \(describe(cause))"
            }
        }
    }

    func count(_ part: Part) {
        let inBackground = phase.isInBackground
        state.withLock {
            let second = $0.backgroundSeconds
            $0.tallies[part, default: Tally()].count(inBackground: inBackground, second: second)
        }
    }

    private func decodeOnce() async throws {
        let reader = try await FrameReader(clip, format: ClipSpec.long.pixelFormat)
        defer { reader.cancel() }
        while try autoreleasepool(invoking: { try reader.next() != nil }) {
            try Task.checkCancellation()
            count(.decode)
        }
    }

    private func encodeOnce() async throws {
        let url = clip.deletingLastPathComponent().appending(path: "background-out.mov")
        let writer = try MovieWriter(.long, to: url)
        defer { writer.cancel() }
        for frame in 0..<300 {
            try await writer.append(pictures.buffers[frame % pictures.buffers.count], frame: frame)
            count(.encode)
        }
        _ = try await writer.finish()
    }

    private func draw() async throws {
        let drawing = try Drawing(), buffer = try makeBuffer(makePool(.long))
        for frame in 0... {
            try autoreleasepool { try drawing.drawTestPicture(frame, into: buffer) }
            count(.metal)
            // Leaves the GPU some room, the question is whether it works, not how fast.
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Whether the app was in the background at all while this ran.
    public var hasBackgroundTime: Bool { state.withLock { $0.backgroundSeconds > 0 } }

    /// The result so far, for the report.
    public func lines() -> [String] {
        state.withLock { state in
            var lines = [
                "Gemessen: \(number(state.foregroundSeconds, 0)) s im Vordergrund, "
                    + "\(number(state.backgroundSeconds, 0)) s im Hintergrund",
            ]
            if state.longestGap > 5 {
                lines.append("Längste Pause ohne Lebenszeichen \(number(state.longestGap, 0)) s: "
                    + "Die App war angehalten oder überlastet")
            }
            for part in Part.allCases {
                let tally = state.tallies[part] ?? Tally()
                lines.append("\(part.rawValue): \(tally.verdict(backgroundSeconds: state.backgroundSeconds)). "
                    + "Vorn \(tally.foreground) Bilder\(rate(tally.foreground, state.foregroundSeconds)), "
                    + "hinten \(tally.background)\(rate(tally.background, state.backgroundSeconds))")
                if let failure = tally.firstFailure {
                    lines.append("  Fehler: \(tally.failures), der erste \(failure)")
                }
            }
            return lines
        }
    }
}

private func rate(_ frames: Int, _ seconds: Double) -> String {
    seconds > 0 ? " (\(number(Double(frames) / seconds)) je Sekunde)" : ""
}

extension BackgroundLoad.Tally {
    mutating func count(inBackground: Bool, second: Double) {
        if inBackground { background += 1 } else { foreground += 1 }
        if inBackground { lastInBackground = (frames, second) }
    }

    /// Whether this part went on in the background, and up to which picture.
    func verdict(backgroundSeconds: Double) -> String {
        guard backgroundSeconds > 0 else { return "im Hintergrund nicht gemessen" }
        guard let last = lastInBackground else { return "im Hintergrund kein Bild, das letzte war Bild \(frames)" }
        return backgroundSeconds - last.second <= 3
            ? "lief im Hintergrund bis zum Schluss, bis Bild \(last.frame)"
            : "lief im Hintergrund bis Bild \(last.frame), dann nach \(number(last.second, 0)) s nicht mehr"
    }
}
