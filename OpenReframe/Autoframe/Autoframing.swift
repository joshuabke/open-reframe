// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import ReframeCore
import SwiftUI

/// Autoframe for an open Project: one run at a time, for all Shots, for picked ones or for one, and what came of it. It runs only when the
/// user asks for it, and changes nothing before its end.
@MainActor @Observable
final class Autoframing {
    enum Wish: Equatable { case all, picked([Range<Int>]), shot(Range<Int>) }

    struct Run: Equatable {
        let wish: Wish
        /// Shots to look at.
        let count: Int
        let attention: Attention
        /// Started by choosing something else to look at, for one Shot.
        let isSwitch: Bool
    }

    private(set) var run: Run?
    /// Shots that are finished. Apart from `run`, so that only the views that show it are drawn again.
    private(set) var done = 0
    /// The Shot for which a Movement is looked for. That is no run: it gives way to everything else.
    private(set) var movementSearch: Range<Int>?
    /// The Movement such a search began with, as long as none has come to its end in that Shot.
    @ObservationIgnored private var unsearched: [Range<Int>: Framing] = [:]
    /// The Shots for which the user wanted something else during a run for several.
    @ObservationIgnored private var stopped: Set<Range<Int>> = []
    /// What the next run for all Shots looks at, and one for a Shot that has no choice of its own yet.
    private(set) var attention = Settings.attention

    private unowned let project: OpenProject
    /// Why the run has ended without a result, as long as the app is not on screen.
    @ObservationIgnored private var untold: String?
    /// Also a run that was cancelled and is still on its way out.
    private var work: Task<Void, Never>?

    init(_ project: OpenProject) { self.project = project }

    /// All Shots wait until every Cut is found, and others until their end is.
    func waits(for wish: Wish) -> Bool {
        switch wish {
        case .all: project.isUnfinished
        case .picked(let shots): shots.contains(where: project.project.isOpen)
        case .shot(let frames): project.project.isOpen(frames)
        }
    }

    /// For all Shots from now on but those that were switched alone. Nothing is searched before the user starts it.
    func switchAttention() {
        attention = attention.other
        Settings.attention = attention
        project.overview.attentionSwitched()
        project.notice.say(attention.inWords)
    }

    /// What one Shot is looked at for.
    func attention(in shot: Shot) -> Attention {
        if let run, run.isSwitch, run.wish == .shot(shot.frames) { return run.attention }
        return shot.attention ?? attention
    }

    /// Looks at something else in this Shot only. A second tap while it still searches takes that back.
    func switchAttention(in shot: Shot) {
        if let run, run.isSwitch, run.wish == .shot(shot.frames) { return cancel() }
        start(.shot(shot.frames), switchingTo: attention(in: shot).other)
    }

    /// - Parameter other: what one Shot is looked at for from now on, if it finds something.
    func start(_ wish: Wish, switchingTo other: Attention? = nil) {
        guard !waits(for: wish) else {
            let words = switch wish {
            case .all: "Autoframe für alle geht, sobald alle Schnitte gefunden sind."
            case .picked: "Autoframe geht hier, sobald das Ende des letzten Shots gefunden ist."
            case .shot: "Autoframe geht hier, sobald das Ende dieses Shots gefunden ist."
            }
            return project.notice.say(words)
        }
        guard run == nil else { return project.notice.say("Autoframe läuft noch.") }
        let start = project.project.shots
        let (shots, attention) = switch wish {
        case .all: (start.forAutoframe, self.attention)
        case .picked(let shots): (shots, self.attention)
        case .shot(let frames): ([frames], other ?? start.index(of: frames).map { self.attention(in: start[$0]) } ?? self.attention)
        }
        guard !shots.isEmpty else { return tell("Du hast jeden Shot einzeln geändert. Autoframe lässt sie, wie sie sind.") }
        cancel()
        let run = Run(wish: wish, count: shots.count, attention: attention, isSwitch: other != nil)
        (self.run, done, untold, stopped) = (run, 0, nil, [])
        let (last, autoframe) = (work, project.autoframe(attention))
        // A Shot that was switched alone keeps its choice, also if it is picked with others.
        let own = if case .picked = wish { start.ownAttention(of: shots) } else { [Range<Int>: Attention]() }
        work = Task { [project] in
            await last?.value
            do {
                let found = try await reporting { show in
                    try await autoframe.run(shots, own: own) { number in
                        show(number)
                        #if DEBUG
                        TestHooks.holdAutoframe(after: number)
                        #endif
                    }
                } to: { if !Task.isCancelled { done = $0 } }
                // The finger comes first.
                while project.isInGesture { try await Task.sleep(for: .milliseconds(50)) }
                try Task.checkCancellation()
                finish(run, found, since: start)
            } catch {
                // Whoever cancelled it has said so already, and there may be another run by now.
                guard !Task.isCancelled else { return }
                Logger.app.error("autoframe: \(error.logText, privacy: .public)")
                self.run = nil
                // `pause` may still be on its way.
                tell(error.isInterruption || UIApplication.shared.applicationState != .active
                    ? Self.interrupted : "Autoframe hat nicht geklappt und nichts geändert. Versuch es noch einmal.")
            }
        }
    }

    /// For a Shot that was just switched to Movement. What it began with stays until something better is found. If nothing is,
    /// if Autoframe is running or the end of the Shot is not found yet, that is not worth a word.
    func findMovement(in shot: Range<Int>) {
        guard run == nil, !waits(for: .shot(shot)) else { return }
        cancel()
        movementSearch = shot
        let (last, start) = (work, project.project.shots)
        let now = start.index(of: shot).map { start[$0] }
        let autoframe = project.autoframe(now.map { attention(in: $0) } ?? attention)
        unsearched[shot] = now?.framing(in: .movement)
        work = Task { [project] in
            await last?.value
            do {
                let found = try await autoframe.movement(in: shot)
                #if DEBUG
                await TestHooks.holdMovement()
                #endif
                // The finger comes first.
                while project.isInGesture { try await Task.sleep(for: .milliseconds(50)) }
                try Task.checkCancellation()
                (movementSearch, unsearched[shot]) = (nil, nil)
                guard let found else { return }
                let before = project.project.shots
                project.complete { $0.withMovement(found, for: shot, since: start) }
                if project.project.shots != before { AccessibilityNotification.Announcement("Start und Ende folgen jetzt dem, was sich bewegt.").post() }
            } catch {
                // There may be another one by now.
                guard !Task.isCancelled else { return }
                Logger.app.error("movement: \(error.logText, privacy: .public)")
                movementSearch = nil
            }
        }
    }

    /// Whether a search was broken off in this Shot, and its Movement is still the one it began with.
    func isMovementUnsearched(in shot: Shot) -> Bool {
        movementSearch != shot.frames && unsearched[shot.frames].map { $0 == shot.framing(in: .movement) } ?? false
    }

    /// The user looks at something else. A Shot must not change behind his back.
    /// - Parameter shot: the one he looks at.
    func stopMovementSearch(unlessIn shot: Range<Int>? = nil) { if let movementSearch, movementSearch != shot { cancel() } }

    /// The user wants something else for this Shot, so nobody needs what is looked for in it. A run for several leaves it out
    /// at its end: a Shot that was moved and put back is as it was, so otherwise it would be set all the same.
    func stop(for shot: Range<Int>) {
        if run?.wish == .shot(shot) || movementSearch == shot { cancel() } else if run != nil { stopped.insert(shot) }
    }

    /// Nothing has changed until then, so nothing has to be taken back.
    func cancel() {
        work?.cancel()
        (run, movementSearch) = (nil, nil)
    }

    /// By the background or an export, which both need the decoder.
    /// - Parameter isLeaving: nobody sees it now, so it is said when the app is back.
    func interrupt(isLeaving: Bool = false) {
        let isRun = run != nil
        cancel()
        guard isRun else { return }
        if isLeaving { untold = Self.interrupted } else { project.overview.say(.words(Self.interrupted)) }
    }

    /// Returns when nothing reads the Proxy any more.
    func ended() async { await work?.value }

    /// The app is back on screen.
    func returned() {
        guard let words = untold else { return }
        untold = nil
        tell(words)
    }

    private static let interrupted = "Autoframe wurde unterbrochen und hat nichts geändert."

    /// Why nothing has changed. In the overview that stays until something else is done.
    private func tell(_ words: String) {
        guard UIApplication.shared.applicationState == .active else { return untold = words }
        if isInOverview { project.overview.say(.words(words)) } else { project.notice.say(words) }
    }

    /// With nothing picked. There a message lasts.
    private var isInOverview: Bool { if case .shots = project.step { !project.overview.isActive } else { false } }

    private func finish(_ run: Run, _ found: AutoframeResult, since start: ShotList) {
        let before = project.project.shots
        self.run = nil
        switch run.wish {
        case .all, .picked:
            var found = found
            found.suggestions.removeAll { stopped.contains($0.shot) }
            found.withoutSubject.removeAll(where: stopped.contains)
            let asked: [Range<Int>] = if case .picked(let picked) = run.wish { picked } else { [] }
            let isStep = project.suggest(found, since: start, asked: asked)
            let shots = project.project.shots
            let set = found.suggestions.compactMap { shots.index(of: $0.shot) }.filter { shots[$0].mode == .autoframe }
            let unsure = set.count { shots[$0].isUnsure }, none = shots.countWithoutSubject(found.withoutSubject)
            let step = Overview.Step.autoframe(set: set.count, unsure: unsure), words = Texts.autoframe(set: set.count, unsure: unsure, withoutSubject: none)
            guard case .shots = project.step else { return project.notice.say(words) }
            if isStep { project.overview.made(step, inWords: words) } else if isInOverview { project.overview.say(.words(words)) }
            if !isInOverview { project.notice.say(words) }
        case .shot(let frames):
            // A Cut was found in it, or the user has split or joined it. The suggestion belongs to other pictures.
            guard let index = before.index(of: frames) else { return project.notice.say("Der Shot hat jetzt andere Schnitte. Autoframe hat dort nichts geändert.") }
            // What the user did meanwhile counts more, and he knows it.
            guard let old = start.index(of: frames), start[old].isFramed(like: before[index]) else { return }
            let isSeen = project.suggest(found, since: start, asked: [frames], isSwitch: run.isSwitch)
            if isSeen { project.overview.made(nil) }
            if found.suggestions.isEmpty, run.attention == .people {
                project.notice.say("In Shot \(index + 1) hat Autoframe kein Motiv gefunden. Er bleibt, wie er ist.")
            } else if found.suggestions.isEmpty {
                // In Autoframe the button for it is right there. In any other Mode there is none.
                let offer = Notice.Offer(name: "Personen zuerst versuchen") { [weak self] in self?.start(run.wish, switchingTo: .people) }
                project.notice.say("In Shot \(index + 1) bewegt sich nichts. Er bleibt, wie er ist.", offer: before[index].mode == .autoframe ? nil : offer)
            } else if run.isSwitch {
                project.notice.say(run.attention.inWords)
            } else if !isSeen {
                project.notice.say("Autoframe schlägt wieder denselben Ausschnitt vor.")
            } else {
                AccessibilityNotification.Announcement("Autoframe hat den Ausschnitt gesetzt.").post()
            }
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
