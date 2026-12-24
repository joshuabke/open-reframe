// Shotwise. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Synchronization

/// Whether the app is on screen. iOS takes the GPU and the coders away when it is not.
public final class AppPhase: Sendable {
    private let state = Mutex((inBackground: false, timesLeft: 0))

    public init() {}

    public func left() { state.withLock { $0 = (true, $0.timesLeft + 1) } }
    public func returned() { state.withLock { $0.inBackground = false } }

    public var isInBackground: Bool { state.withLock { $0.inBackground } }
    var timesLeft: Int { state.withLock { $0.timesLeft } }
}

/// One measurement. A failure ends only this one.
public struct MeasureStep: Sendable {
    let id: String
    let title: String
    let needsForeground: Bool
    let run: @Sendable (StepContext) async throws -> Void

    public init(
        id: String, title: String, needsForeground: Bool = true,
        run: @escaping @Sendable (StepContext) async throws -> Void
    ) {
        self.id = id
        self.title = title
        self.needsForeground = needsForeground
        self.run = run
    }
}

/// What a measurement writes to.
public struct StepContext: Sendable {
    let store: ReportStore
    let id: String
    let title: String
    let status: @Sendable (String) -> Void

    public func log(_ line: String) { store.change(id) { $0.lines.append(line) } }
    public func replaceLines(_ lines: [String]) { store.change(id) { $0.lines = lines } }

    /// Shown while the step runs, not part of the report.
    public func progress(_ text: String) { status(text) }

    /// Writes down an answer, or why there is none. Not getting it is no failure of the step.
    func note(_ what: String, _ body: () async throws -> String) async {
        do { log("\(what): \(try await body())") } catch { log("\(what): \(describe(error))") }
    }

    /// Part of a step that may fail while the rest goes on. The step then counts as failed.
    func attempt(_ what: String, _ body: () async throws -> String) async {
        do { log("\(what): \(try await body())") } catch {
            let text = "\(what): \(describe(error))"
            store.change(id) { $0.failures.append(text) }
        }
    }
}

/// Runs the steps the report still has open, one after the other.
public func runSteps(
    _ steps: [MeasureStep], store: ReportStore, phase: AppPhase, status: @escaping @Sendable (String) -> Void
) async {
    store.plan(steps)
    for (index, step) in steps.enumerated() where store.isOpen(step.id) {
        while step.needsForeground && phase.isInBackground {
            status("Zurück in die App wechseln, dann geht es weiter")
            try? await Task.sleep(for: .milliseconds(500))
        }
        let context = StepContext(store: store, id: step.id, title: step.title) {
            status("Schritt \(index + 1) von \(steps.count): \($0)")
        }
        context.progress(step.title)
        // The coders of the step before give their memory back with a delay.
        try? await Task.sleep(for: .seconds(1))
        let timesLeft = phase.timesLeft
        store.change(step.id) { $0.state = .running }

        let meter = MemoryMeter()
        let sampling = Task.detached(priority: .high) { await meter.run() }
        let heat = thermalWord()
        let watch = Stopwatch(), before = meter.result.peak
        var failure: String?
        do { try await step.run(context) } catch { failure = describe(error) }
        sampling.cancel()
        meter.sample()

        let memory = meter.result
        var conditions = "Dauer \(minutes(watch.seconds)), Wärme \(heat) bis \(thermalWord()), "
            + "Speicher der App \(megabytes(before)) bis \(megabytes(memory.peak))"
        if memory.lowestAvailable > 0 { conditions += ", mindestens \(megabytes(memory.lowestAvailable)) frei" }
        store.change(step.id) {
            if let failure { $0.failures.append(failure) }
            if step.needsForeground && phase.timesLeft != timesLeft {
                $0.failures.append("Die App war zwischendurch nicht im Vordergrund, die Werte zählen nicht")
            }
            $0.state = $0.failures.isEmpty ? .done : .failed
            $0.conditions = conditions
        }
    }
    store.change { $0.finished = Date() }
    status("Fertig")
}
