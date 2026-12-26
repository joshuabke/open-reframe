// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import BackgroundTasks
import MeasureKit
import Synchronization
import UIKit

let backgroundStepID = "background"
private let backgroundSeconds = 180.0

/// How long decoding, encoding and Metal go on once the app has left the screen. The time for it is requested before
/// the step runs, see `requestBackgroundTime`.
func backgroundStep(
    _ load: Result<BackgroundLoad, any Error>, request: Task<Grant<any BackgroundTime>, Never>?
) -> MeasureStep {
    MeasureStep(id: backgroundStepID, title: "Im Hintergrund", needsForeground: false) { context in
        let load = try load.get(), seconds = backgroundSeconds
        context.progress("Noch in der App bleiben, es geht gleich los")
        guard let grant = await request?.value else { throw MeasureError("Keine Zeit im Hintergrund angefordert") }
        var head = grant.lines
        context.replaceLines(head)
        grant.failures.forEach(context.fail)
        if grant.leftTooEarly {
            throw MeasureError("Zu früh verlassen: Die App muss offen bleiben, bis sie zum Wechseln auffordert. "
                + "Nicht gemessen, bitte neu messen")
        }
        let time: any BackgroundTime
        if let granted = grant.time { time = granted } else {
            head.append("Stattdessen die kurze Zeit, die jede App bekommt")
            time = await ShortTime.start()
        }

        let lastWrite = Mutex(Stopwatch())
        let fixed = head
        let ending = await load.run(seconds: seconds, expired: { time.isExpired }) { background in
            time.report(background, of: seconds)
            context.progress(background > 0
                ? "Im Hintergrund seit \(Int(background)) von \(Int(seconds)) Sekunden"
                : "Jetzt zum Home-Bildschirm wechseln, nach drei Minuten zurückkommen")
            // The system may end the app at any moment, so the state so far is kept.
            let isDue = lastWrite.withLock { last in
                if last.seconds < 5 { return false }
                last = Stopwatch()
                return true
            }
            if isDue { context.replaceLines(fixed + load.lines()) }
        }
        let end = switch ending {
        case .completed: "Ende: nach \(Int(seconds)) s im Hintergrund wie geplant"
        case .returned: "Ende: Die App wurde wieder geöffnet"
        case .expired: "Ende: Das System hat die Zeit im Hintergrund beendet"
        case .neverLeft: "Ende: Die App wurde nicht verlassen"
        }
        context.replaceLines(fixed + load.lines() + [end])
        // Last, because the app may be suspended at once.
        await time.finish()
        if !load.hasBackgroundTime { throw MeasureError("Im Hintergrund nicht gemessen") }
    }
}

/// A continued processing task, with the GPU if the iPhone offers that. Called at the tap, before anything else: the
/// system only accepts the request while the app is on screen.
@MainActor
func requestBackgroundTime(
    phase: AppPhase, title: String = "Open Reframe misst", subtitle: String = "Nach drei Minuten wieder öffnen"
) async -> Grant<any BackgroundTime> {
    var offers: [Offer<any BackgroundTime>] = [], line = "Fortgesetzte Aufgabe: gibt es erst ab iOS 26"
    if #available(iOS 26, *) {
        let offersGPU = BGTaskScheduler.supportedResources.contains(.gpu)
        line = "supportedResources: \(offersGPU ? "GPU" : "keine GPU")"
        offers = (offersGPU ? [true, false] : [false]).map { gpu in
            Offer("Fortgesetzte Aufgabe \(gpu ? "mit" : "ohne") GPU") {
                try await ContinuedTask.start(gpu: gpu, title: title, subtitle: subtitle)
            }
        }
    }
    var grant = await firstGrant(of: offers, phase: phase)
    grant.lines.insert(line, at: 0)
    return grant
}

@available(iOS 26, *)
private final class ContinuedTask: BackgroundTime {
    /// The task is only touched under the lock.
    private struct State: @unchecked Sendable {
        var task: BGContinuedProcessingTask?
        var isExpired = false
    }

    private let state = Mutex(State())

    static func start(gpu: Bool, title: String, subtitle: String) async throws -> ContinuedTask {
        // A name may be registered only once, so every task gets a new one.
        let name = "\(Bundle.main.bundleIdentifier!).background.\(UUID().uuidString)"
        let continued = ContinuedTask()
        guard BGTaskScheduler.shared.register(forTaskWithIdentifier: name, using: nil, launchHandler: { task in
            if let task = task as? BGContinuedProcessingTask { continued.begin(task) }
        }) else { throw MeasureError("Name der Aufgabe nicht erlaubt") }

        let request = BGContinuedProcessingTaskRequest(
            identifier: name, title: title, subtitle: subtitle)
        request.strategy = .fail
        if gpu { request.requiredResources = .gpu }
        try BGTaskScheduler.shared.submit(request)
        for _ in 0..<100 where !continued.isRunning { try await Task.sleep(for: .milliseconds(100)) }
        guard continued.isRunning else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: name)
            throw MeasureError("angenommen, aber nach 10 s nicht gestartet")
        }
        return continued
    }

    private var isRunning: Bool { state.withLock { $0.task != nil } }
    var isExpired: Bool { state.withLock { $0.isExpired } }

    private static let units = 100_000.0

    private func begin(_ task: BGContinuedProcessingTask) {
        task.progress.totalUnitCount = Int64(Self.units)
        task.expirationHandler = { [self] in end(expired: true) }
        nonisolated(unsafe) let task = task
        state.withLock { $0.task = task }
    }

    func report(_ done: Double, of total: Double) {
        let units = Int64(min(done / total, 1) * Self.units)
        state.withLock { state in
            // Never back, that would look stuck.
            if let progress = state.task?.progress { progress.completedUnitCount = max(progress.completedUnitCount, units) }
        }
    }

    func say(_ title: String, _ subtitle: String) { state.withLock { $0.task?.updateTitle(title, subtitle: subtitle) } }

    func finish() async { end(expired: false) }

    private func end(expired: Bool) {
        state.withLock {
            $0.task?.setTaskCompleted(success: !expired)
            $0.task = nil
            if expired { $0.isExpired = true }
        }
    }
}

private final class ShortTime: BackgroundTime {
    private let state = Mutex((id: UIBackgroundTaskIdentifier.invalid, isExpired: false))

    @MainActor static func start() -> ShortTime {
        let time = ShortTime()
        let id = UIApplication.shared.beginBackgroundTask { time.end(expired: true) }
        time.state.withLock { $0.id = id }
        return time
    }

    var isExpired: Bool { state.withLock { $0.isExpired } }
    func report(_ done: Double, of total: Double) {}
    func say(_ title: String, _ subtitle: String) {}
    func finish() async { await end(expired: false) }

    @MainActor private func end(expired: Bool) {
        let id = state.withLock { state in
            defer { state = (.invalid, state.isExpired || expired) }
            return state.id
        }
        if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
    }
}
