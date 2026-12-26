// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Synchronization

/// Everything that was measured in one go. The text is what gets shared, the JSON lets a later start go on.
public struct Report: Codable, Sendable, Equatable {
    public enum State: String, Codable, Sendable {
        case open, running, done, failed, interrupted
    }

    public struct Step: Codable, Sendable, Equatable {
        public var id: String
        public var title: String
        public var state = State.open
        public var lines: [String] = []
        public var failures: [String] = []
        /// Duration, memory and heat, written when the step ends.
        public var conditions: String?
    }

    public var started = Date()
    public var finished: Date?
    public var steps: [Step] = []

    public var status: String {
        if finished != nil { return "fertig" }
        let ended = steps.count { $0.state != .open && $0.state != .running }
        let running = steps.contains { $0.state == .running }
        return (running ? "läuft" : "nicht fertig") + ", \(ended) von \(steps.count)"
    }

    /// Only the search for Cuts was measured.
    public var isSearch: Bool { steps.contains { $0.id.hasPrefix(searchPrefix) } }

    /// The search and everything without the GPU.
    public var isEverything: Bool { steps.contains { $0.id.hasPrefix(awayPrefix) } }

    public var text: String {
        let date = started.formatted(
            .dateTime.day(.twoDigits).month(.twoDigits).year().hour().minute().locale(Locale(identifier: "de_DE")))
        var lines = ["Open Reframe: Messung", "Status: \(status)", "Begonnen: \(date)"]
        for step in steps {
            let mark = switch step.state {
            case .open: "OFFEN"
            case .running: "LÄUFT"
            case .done: "OK"
            case .failed: "FEHLER"
            case .interrupted: "ABGEBROCHEN"
            }
            lines += ["", "[\(mark)] \(step.title)"]
            lines += (step.lines + step.failures.map { "Fehler: \($0)" } + [step.conditions].compactMap { $0 })
                .map { "  \($0)" }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Holds the report and writes it after every change, so that nothing is lost if the system ends the app.
public final class ReportStore: Sendable {
    public static let textFile = "bericht.txt"
    private static let stateFile = "bericht.json"

    private let directory: URL
    private let current: Mutex<Report?>
    private let onChange: @Sendable (Report) -> Void

    /// Reads the report of the last run. A step that was running then did not survive it.
    public init(directory: URL, onChange: @escaping @Sendable (Report) -> Void = { _ in }) {
        self.directory = directory
        self.onChange = onChange
        var report = (try? Data(contentsOf: directory.appending(path: Self.stateFile)))
            .flatMap { try? JSONDecoder().decode(Report.self, from: $0) }
        for index in report?.steps.indices ?? 0..<0 where report!.steps[index].state == .running {
            report!.steps[index].state = .interrupted
            report!.steps[index].failures.append(
                "Die App wurde hier beendet, vom System (oft wegen zu wenig Speicher) oder von Hand")
        }
        current = Mutex(report)
        if report != nil { change { _ in } }
    }

    public var report: Report? { current.withLock { $0 } }

    public func startOver() { change { $0 = Report() } }

    /// Adds the steps the report does not know yet.
    func plan(_ steps: [MeasureStep]) {
        change { report in
            for step in steps where !report.steps.contains(where: { $0.id == step.id }) {
                report.steps.append(Report.Step(id: step.id, title: step.title))
            }
        }
    }

    func isOpen(_ id: String) -> Bool {
        report?.steps.contains { $0.id == id && $0.state == .open } ?? false
    }

    /// Whether going on would run this step: it is open, or not planned yet.
    public func needs(_ id: String) -> Bool {
        isOpen(id) || !(report?.steps.contains { $0.id == id } ?? false)
    }

    func change(_ id: String, _ body: (inout Report.Step) -> Void) {
        change { report in
            if let index = report.steps.firstIndex(where: { $0.id == id }) { body(&report.steps[index]) }
        }
    }

    func change(_ body: (inout Report) -> Void) {
        let report = current.withLock { current in
            var report = current ?? Report()
            body(&report)
            current = report
            // Written under the lock, so an older state never replaces a newer one. Readable on a locked iPhone.
            let options: Data.WritingOptions = [.atomic, .noFileProtection]
            try? Data(report.text.utf8).write(to: directory.appending(path: Self.textFile), options: options)
            try? JSONEncoder().encode(report).write(to: directory.appending(path: Self.stateFile), options: options)
            return report
        }
        onChange(report)
    }
}
