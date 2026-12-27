// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// What is chosen in the overview, and what happens to it. The Shots themselves are only in `OpenProject`.
@MainActor @Observable
final class Overview {
    /// "Alle", "Ähnliche", "Einzeln".
    enum Kind: CaseIterable { case all, similar, single }

    /// Whether a finger moves the picked pictures in "Ähnliche" right away. Otherwise "Verschieben" is tapped first, as in the
    /// other two, and "Umordnen" is next to the large button.
    static let dragsAtOnce = true

    /// Something that undo takes back.
    enum Step: Equatable {
        case moved(Int), reset(Int), sorted(Int)
        case autoframe(set: Int, unsure: Int)
    }

    /// One at a time, until something else is done.
    enum Message: Equatable {
        case step(Step, offer: Offer)
        case words(String)
    }

    enum Offer { case undo, redo }

    /// Where the list has to go.
    enum Goal: Equatable {
        /// Only as far as needed to see it.
        case shot(Int)
        /// The heading to the top, unless all of the Group is seen.
        case group(ShotGroup)
    }

    private(set) var kind = Kind.all
    private(set) var isMoving = false
    /// "Wohin gehört …?" is open.
    private(set) var isSorting = false
    private var picks = ShotPicks()
    /// Taps take single Shots out of this Group and put them back, also after the last one is out.
    private var groupAtHand: Int?
    private(set) var groups: [ShotGroup] = []
    private var numbers = GroupNumbers()
    private(set) var message: Message?
    /// The first frame of a Shot that has a line around it for a moment.
    private(set) var flashed: Int?
    /// With a number, so that the same one counts again.
    private(set) var goal: (goal: Goal, number: Int)?
    /// The steps since Shots were picked, and those that undo has taken back. Nil is one from elsewhere.
    private var done: [Step?] = []
    private var undone: [Step?] = []
    /// Nobody has moved a Group yet, so nobody knows that it works.
    private(set) var hasDragged = false

    @ObservationIgnored private(set) lazy var moving = Moving(project, self)
    /// The list rolls or a finger is on it. Shots that are found meanwhile wait, otherwise it would jump under the finger.
    @ObservationIgnored private var isListBusy = false
    @ObservationIgnored private var areGroupsLate = false
    /// What was at the top of the list before Groups have grown, and where.
    @ObservationIgnored private(set) var anchor: (shot: Int, place: CGFloat)?
    @ObservationIgnored private var lastUnsure: Int?
    @ObservationIgnored private var fading: Task<Void, Never>?
    private unowned let project: OpenProject

    init(_ project: OpenProject) { self.project = project }

    private var shots: ShotList { project.project.shots }

    // MARK: What is chosen

    /// Without those that are gone.
    var picked: Set<Int> { Set(picks.shots.filter(isThere)) }

    /// Something is picked or being moved: undo, redo and "Fertig" are in the header.
    var isActive: Bool { isMoving || picks.shots.contains(where: isThere) }

    /// Nothing can be done as long as nothing is picked.
    var hasTarget: Bool { kind == .all || picks.shots.contains(where: isThere) }

    /// The Shot the large button opens. The one that was tapped or moved last, as long as something is picked.
    var named: Int? { kind == .all || !isActive ? nil : picks.last.flatMap(index(of:)) }

    /// The Shot in the whole picture of "Einzeln", the last one that was picked.
    var shown: Int? { picks.shots.last { isThere($0) }.flatMap(index(of:)) }

    /// What to do next, as long as nothing has happened.
    var hint: LocalizedStringKey? {
        if isMoving, !hasTarget { return "Tippe auf einen Shot" }
        let isNew = isMoving ? !done.contains { $0 != nil } : isActive && !hasDragged
        return canDrag && isNew ? "Zieh in einem der Bilder" : nil
    }

    /// Fingers on a picked picture move it.
    var canDrag: Bool { kind == .all ? isMoving : kind == .similar && hasTarget && (isMoving || Self.dragsAtOnce) }

    private func isThere(_ start: Int) -> Bool { index(of: start) != nil }
    private func index(of start: Int) -> Int? { shots.index(at: start).flatMap { shots[$0].start == start ? $0 : nil } }

    func start(of index: Int) -> Int { shots[index].start }

    func group(of start: Int) -> ShotGroup? { groups.first { $0.shots.contains(start) } }

    func choose(_ new: Kind) {
        guard new != kind else { return }
        leaveList()
        let wasActive = isActive
        // In "Ähnliche" the pictures are somewhere else.
        if new == .similar || kind == .similar { moving.places = PicturePlaces() }
        (kind, groupAtHand) = (new, nil)
        if new == .similar { sortOut() }
        // What the app has picked for "Einzeln" is nothing the user wants to go on with elsewhere.
        if new == .all || picks.isSuggested { picks.clear() }
        if isMoving { showSomething() }
        chosen(wasActive)
    }

    /// The whole picture of "Einzeln" always shows a Shot at first, the one the editor has shown last.
    private func showSomething() {
        if kind == .single, shown == nil { picks.suggest(project.editing?.shot.start ?? shots.range.lowerBound) }
    }

    /// A tap on a Shot.
    func tap(_ start: Int) {
        guard kind != .all, isThere(start) else { return }
        leaveList()
        let (wasActive, picked) = (isActive, picked)
        if kind == .similar, let group = group(of: start) {
            if groupAtHand == group.number || !picked.isDisjoint(with: group.shots) {
                picks.tap(start)
            } else {
                picks.pick(shots.picked(byTapping: start, in: group.shots).sorted(), tapped: start)
                go(to: .group(group))
            }
            groupAtHand = group.number
        } else {
            // One Group at a time, or several without one.
            if kind == .similar, picked.contains(where: { self.group(of: $0) != nil }) { picks.clear() }
            groupAtHand = nil
            picks.tap(start)
        }
        chosen(wasActive)
    }

    /// The circle in the heading: all of the Group, or none.
    func tapAll(of group: ShotGroup) {
        leaveList()
        let wasActive = isActive
        if picked.isSuperset(of: group.shots) { picks.clear() } else {
            picks.pick(group.shots, tapped: group.shots[0])
            go(to: .group(group))
        }
        groupAtHand = group.number
        chosen(wasActive)
    }

    /// The picked Shots are moved in the picture of this one.
    func moves(at start: Int) { picks.move(at: start) }

    private func chosen(_ wasActive: Bool) {
        if !wasActive, isActive { (done, undone) = ([], []) }
        if wasActive, !isActive { settle() } else { message = nil }
    }

    /// "Verschieben".
    func startMoving() {
        leaveList()
        if !isActive { (done, undone) = ([], []) }
        (isMoving, message) = (true, nil)
        showSomething()
    }

    /// "Fertig".
    func finish() {
        leaveList()
        (isMoving, groupAtHand) = (false, nil)
        picks.clear()
        settle()
    }

    /// Nothing is picked any more. The last step can still be taken back.
    private func settle() {
        let last = done.last ?? nil
        (done, undone) = (last.map { [$0] } ?? [], [])
        message = last.map { .step($0, offer: .undo) }
    }

    /// The editor or the export comes. There other steps are made.
    func leave() {
        finish()
        (message, done, flashed) = (nil, [], nil)
    }

    /// Another part of the video.
    func startAnew() {
        leave()
        (kind, groups, numbers) = (.all, [], GroupNumbers())
    }

    private func leaveList() {
        moving.dropDragging()
        isSorting = false
    }

    // MARK: Groups

    /// Other Shots, other Groups or more of them that have been looked at.
    /// - Parameter isFound: nobody has asked for it, so it must not move the list under a finger.
    func sortOut(isFound: Bool = false) {
        guard kind == .similar else { return }
        if isFound, isListBusy || moving.isDown { return areGroupsLate = true }
        areGroupsLate = false
        let new = numbers.number(shots.groups(project.looks.distances))
        guard new != groups else { return }
        anchor = isFound ? moving.anchor : nil
        groups = new
    }

    func listIsBusy(_ isBusy: Bool) {
        isListBusy = isBusy
        catchUp()
    }

    /// The finger is lifted, or the list stands still.
    func catchUp() { if areGroupsLate { sortOut(isFound: true) } }

    func startSorting() {
        moving.dropDragging()
        (isSorting, message) = (true, nil)
    }

    func stopSorting() { isSorting = false }

    /// Where the picked Shots can go.
    var targets: [GroupTarget] {
        let picked = picked
        let isGrouped = picked.contains { group(of: $0) != nil }
        return (isGrouped ? [.none] : []) + (picked.count > 1 ? [.new] : []) + groups.map { .group(of: $0.shots[0]) }
    }

    func sort(to target: GroupTarget) {
        isSorting = false
        let picked = picked
        change(.sorted(picked.count)) { [distances = project.looks.distances] in $0.regrouped(picked, to: target, distances) }
        let first = shots.first { picked.contains($0.start) }?.start
        guard let first else { return }
        groupAtHand = group(of: first)?.number
        go(to: .shot(first))
    }

    // MARK: Steps

    func autoframe() {
        leaveList()
        message = nil
        project.autoframing.start(kind == .all ? .all : .picked(shots.filter { [picked] in picked.contains($0.start) }.map(\.frames)))
    }

    /// There is something to put back.
    var canReset: Bool { centring(shots) != shots }

    /// All Shots but those that were changed alone, or the picked ones.
    func reset() {
        // For Autoframe a Shot that was moved and put back is as it was, so a run would still set it at its end.
        if kind == .all { project.autoframing.cancel() } else {
            let picked = picked
            for shot in shots where picked.contains(shot.start) { project.autoframing.stop(for: shot.frames) }
        }
        let centring = centring, count = centring(shots).countChanged(since: shots)
        change(.reset(count), centring)
        if isActive { project.notice.say("\(Texts.shots(count)) zurückgesetzt") }
    }

    private var centring: (ShotList) -> ShotList {
        let picked = kind == .all ? nil : picked
        return { shots in picked.map { shots.each($0) { $0.centred($1) } } ?? shots.allCentred() }
    }

    /// - Parameter edit: must not read the Project, which is being changed while it runs. That includes `picked`.
    func change(_ step: Step, _ edit: (ShotList) -> ShotList) {
        moving.dropDragging()
        if project.edit(edit) { made(step) }
    }

    /// Something that undo takes back has happened.
    /// - Parameter step: nil if it does not belong to the overview.
    /// - Parameter words: for VoiceOver, if there is more to say.
    func made(_ step: Step?, inWords words: String? = nil) {
        done.append(step)
        undone = []
        if case .moved = step { hasDragged = true }
        if case .autoframe = step { lastUnsure = nil }
        if isActive || step == nil { message = nil } else if let step { say(.step(step, offer: .undo), inWords: words) }
    }

    /// The notice about it takes the place of the message.
    func attentionSwitched() { message = nil }

    /// In the overview it stays until something else is done.
    func say(_ message: Message, inWords words: String? = nil) {
        self.message = message
        AccessibilityNotification.Announcement(words ?? Texts.message(message)).post()
    }

    func undo() {
        moving.dropDragging()
        let old = shots
        project.undo()
        undone.append(done.popLast() ?? nil)
        went(undone.last ?? nil, offer: .redo, from: old)
    }

    func redo() {
        moving.dropDragging()
        let old = shots
        project.redo()
        done.append(undone.popLast() ?? nil)
        went(done.last ?? nil, offer: .undo, from: old)
    }

    /// Nobody understands a step that changes something out of sight. It may have been another Shot than the picked ones.
    private func went(_ step: Step?, offer: Offer, from old: ShotList) {
        if !isActive { return step.map { say(.step($0, offer: offer)) } ?? (message = nil) }
        let changed = shots.filter { shot in old.index(at: shot.start).map { old[$0] != shot } ?? true }.map(\.start)
        if kind != .all, let first = changed.first, picked.isDisjoint(with: changed) { flash(first) }
    }

    // MARK: Going there

    /// The next Shot with a "?", after the last one the first again.
    func showNextUnsure() {
        let unsure = shots.filter(\.isUnsure).map(\.start)
        guard let next = unsure.first(where: { $0 > lastUnsure ?? -1 }) ?? unsure.first else { return }
        lastUnsure = next
        flash(next)
        if let index = index(of: next) { AccessibilityNotification.Announcement("Shot \(index + 1)").post() }
    }

    private func flash(_ start: Int) {
        go(to: .shot(start))
        flashed = start
        fading?.cancel()
        fading = Task {
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { flashed = nil }
        }
    }

    private func go(to goal: Goal) { self.goal = (goal, (self.goal?.number ?? 0) + 1) }
}

extension Texts {
    static func message(_ message: Overview.Message) -> String {
        switch message {
        case .words(let words): words
        case .step(let step, .redo): undone(step)
        case .step(.moved(let count), _): "\(shots(count)) verschoben"
        case .step(.reset(let count), _): "\(shots(count)) zurückgesetzt"
        case .step(.sorted(let count), _): "\(shots(count)) umgeordnet"
        case .step(.autoframe(0, _), _): "Autoframe: nichts gefunden"
        case .step(.autoframe(let set, 0), _): "Autoframe: \(shots(set)) gesetzt"
        case .step(.autoframe(let set, let unsure), _): "Autoframe: \(shots(set)) gesetzt, \(unsure) unsicher"
        }
    }

    private static func undone(_ step: Overview.Step) -> String {
        let what = switch step {
        case .moved: "Verschieben"
        case .reset: "Zurücksetzen"
        case .sorted: "Umordnen"
        case .autoframe: "Autoframe"
        }
        return what + " rückgängig gemacht"
    }
}
