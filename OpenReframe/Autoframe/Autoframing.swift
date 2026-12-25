// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import ReframeCore
import SwiftUI

/// Autoframe for an open Project: one run at a time, for all Shots or for one, and what came of it. It runs only when the
/// user asks for it, and changes nothing before its end.
@MainActor @Observable
final class Autoframing {
    enum Wish: Equatable { case all, shot(Range<Int>) }

    struct Run: Equatable {
        let wish: Wish
        /// Shots to look at.
        let count: Int
    }

    /// What the overview says about the last run.
    enum Note: Equatable {
        /// - Parameter before: the Shots right before they were changed. Undo leads back to them.
        case found(withoutSubject: [Range<Int>], before: ShotList)
        case allChangedByHand, interrupted, failed
    }

    private(set) var run: Run?
    /// Shots that are finished. Apart from `run`, so that only the views that show it are drawn again.
    private(set) var done = 0
    private(set) var note: Note?
    /// The overview shows only the Shots with a "?".
    var showsOnlyUnsure = false

    private unowned let project: OpenProject
    /// Also a run that was cancelled and is still on its way out.
    private var work: Task<Void, Never>?

    init(_ project: OpenProject) { self.project = project }

    func start(_ wish: Wish) {
        guard run == nil else { return project.say("Autoframe läuft noch.") }
        let start = project.project.shots
        let shots = if case .shot(let frames) = wish { [frames] } else { start.forAutoframe }
        guard !shots.isEmpty else { return end(.allChangedByHand) }
        (run, done, note) = (Run(wish: wish, count: shots.count), 0, nil)
        let (last, autoframe) = (work, project.autoframe)
        work = Task { [project] in
            await last?.value
            do {
                let found = try await reporting { show in
                    try await autoframe.run(shots) { number in
                        show(number)
                        #if DEBUG
                        TestHooks.holdAutoframe(after: number)
                        #endif
                    }
                } to: { if !Task.isCancelled { done = $0 } }
                // The finger comes first.
                while project.isInGesture { try await Task.sleep(for: .milliseconds(50)) }
                try Task.checkCancellation()
                finish(wish, found, since: start)
            } catch {
                // Whoever cancelled it has said so already, and there may be another run by now.
                guard !Task.isCancelled else { return }
                Logger.app.error("autoframe: \(error.logText, privacy: .public)")
                run = nil
                // `pause` may still be on its way.
                end(error.isInterruption || UIApplication.shared.applicationState != .active ? .interrupted : .failed)
            }
        }
    }

    /// Nothing has changed until then, so nothing has to be taken back.
    func cancel() {
        work?.cancel()
        run = nil
    }

    /// By the background or an export, which both need the decoder.
    func interrupt() {
        guard run != nil else { return }
        cancel()
        note = .interrupted
    }

    /// Returns when nothing reads the Proxy any more.
    func ended() async { await work?.value }

    /// The app is back on screen. In the editor nobody else says why nothing has changed.
    func returned() { if case .interrupted? = note { project.say(note?.words ?? "") } }

    /// The editor is opened: whoever goes on working knows that nothing has changed.
    func goOn() { if note?.words != nil { note = nil } }

    /// After undo: what the run said is no longer true.
    func wasUndone() { if case .found(_, let before)? = note, before == project.project.shots { note = nil } }

    private func end(_ note: Note) {
        self.note = note
        project.say(note.words ?? "")
    }

    private func finish(_ wish: Wish, _ found: AutoframeResult, since start: ShotList) {
        let before = project.project.shots
        run = nil
        switch wish {
        case .all:
            project.edit { $0.withSuggestions(found, since: start) }
            note = .found(withoutSubject: found.withoutSubject, before: before)
            let shots = project.project.shots
            let set = found.suggestions.compactMap { shots.index(of: $0.shot) }.filter { shots[$0].mode == .autoframe }
            project.say(Texts.autoframe(set: set.count, unsure: set.count { shots[$0].isUnsure }, withoutSubject: shots.countWithoutSubject(found.withoutSubject)))
        case .shot(let frames):
            // What the user did meanwhile counts more, and he knows it.
            guard let index = before.index(of: frames), start.index(of: frames).map({ start[$0] }) == before[index] else { return }
            project.edit { $0.withSuggestions(found, since: start, asked: frames) }
            if found.suggestions.isEmpty {
                project.say("In Shot \(index + 1) hat Autoframe kein Motiv gefunden. Er bleibt, wie er ist.")
            } else if project.project.shots == before {
                project.say("Autoframe schlägt wieder denselben Ausschnitt vor.")
            } else {
                AccessibilityNotification.Announcement("Autoframe hat den Ausschnitt gesetzt.").post()
            }
        }
    }
}

extension Autoframing.Note {
    /// Nil if the Shots themselves tell it.
    var words: String? {
        switch self {
        case .found: nil
        case .allChangedByHand: "Du hast jeden Shot einzeln geändert. Autoframe lässt sie, wie sie sind."
        case .interrupted: "Autoframe wurde unterbrochen und hat nichts geändert."
        case .failed: "Autoframe hat nicht geklappt und nichts geändert. Versuch es noch einmal."
        }
    }
}

extension Texts {
    /// "Autoframe hat 9 Shots gesetzt, bei 3 war es unsicher. In 2 Shots war kein Motiv zu finden."
    static func autoframe(set: Int, unsure: Int, withoutSubject: Int) -> String {
        guard set > 0 else { return withoutSubject > 0 ? "Autoframe hat kein Motiv gefunden. Alle Shots bleiben, wie sie sind." : "Autoframe hat nichts geändert." }
        return "Autoframe hat \(shots(set)) gesetzt" + (unsure > 0 ? ", bei \(unsure) war es unsicher." : ".")
            + (withoutSubject > 0 ? " " + self.withoutSubject(withoutSubject) : "")
    }

    static func withoutSubject(_ count: Int) -> String {
        count == 1 ? "In 1 Shot war kein Motiv zu finden, er bleibt, wie er ist." : "In \(count) Shots war kein Motiv zu finden, sie bleiben, wie sie sind."
    }

    static func shots(_ count: Int) -> String { count == 1 ? "1 Shot" : "\(count) Shots" }
}
