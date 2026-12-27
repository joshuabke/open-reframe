// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// An open Project with undo and redo. They keep whole Shot lists as values, in memory, until the Project is closed.
public struct ProjectEditor: Sendable {
    public private(set) var project: Project
    private var past: [ShotList] = []
    private var future: [ShotList] = []
    /// The Shots a gesture began with.
    private var gestureStart: ShotList?

    static let mostSteps = 100

    public init(_ project: Project) { self.project = project }

    public var canUndo: Bool { !past.isEmpty || gestureStart.map { $0 != project.shots } ?? false }
    public var canRedo: Bool { !future.isEmpty }

    /// A finger is on a Shot. An edit from elsewhere would end the gesture, and the rest of it would begin anew.
    public var isInGesture: Bool { gestureStart != nil }

    /// One step for undo, or none if nothing changes: `editor.edit { $0.split(at: 120) }`.
    /// - Returns: whether it was one.
    @discardableResult public mutating func edit(_ change: (ShotList) -> ShotList) -> Bool {
        endGesture()
        gesture(change)
        return endGesture()
    }

    /// For every movement of the fingers. `change` always gets the Shots from the beginning of the gesture and applies
    /// the whole way since then, which may have more Shots by now, see `add`. All of it is one step.
    public mutating func gesture(_ change: (ShotList) -> ShotList) {
        let start = gestureStart ?? project.shots
        let result = change(start)
        precondition(result.range == start.range)
        gestureStart = start
        project.shots = result
    }

    /// - Returns: whether the gesture has changed something, so that it is a step.
    @discardableResult public mutating func endGesture() -> Bool {
        guard let start = gestureStart else { return false }
        gestureStart = nil
        guard start != project.shots else { return false }
        past = (past + [start]).suffix(Self.mostSteps)
        future = []
        return true
    }

    public mutating func undo() {
        endGesture()
        guard let shots = past.popLast() else { return }
        future.append(project.shots)
        project.shots = shots
    }

    public mutating func redo() {
        endGesture()
        guard let shots = future.popLast() else { return }
        past.append(project.shots)
        project.shots = shots
    }

    /// Something that belongs to an edit but took longer. It is no step of its own: undo goes back to before that edit, and
    /// never to what was there while it was awaited. A gesture has to be over.
    public mutating func complete(_ change: (ShotList) -> ShotList) {
        precondition(!isInGesture)
        let shots = change(project.shots)
        guard shots != project.shots else { return }
        project.shots = shots
        spread(change)
    }

    /// What Autoframe has found, see `ShotList.withSuggestions`. One step for undo, or none if nobody sees a difference, for
    /// example because only the ends of a Movement are new that is not switched on. They are kept all the same.
    /// - Returns: whether something is seen.
    public mutating func suggest(_ found: AutoframeResult, since start: ShotList, asked: [Range<Int>] = [], isSwitch: Bool = false) -> Bool {
        endGesture()
        let change = { (shots: ShotList) in shots.withSuggestions(found, since: start, asked: asked, isSwitch: isSwitch) }
        let (old, new) = (project.shots, change(project.shots))
        let isSeen = !zip(old, new).allSatisfy { $0.looks(like: $1) }
        if isSeen { edit(change) } else { complete(change) }
        return isSeen
    }

    /// Everything that is no edit of the Shots: target ratio, Range, a search that starts or fails. If the Shots become
    /// others, the steps so far no longer fit and are dropped. Otherwise a gesture goes on.
    public mutating func update(_ change: (inout Project) -> Void) {
        let shots = project.shots
        change(&project)
        if project.shots != shots { (past, future, gestureStart) = ([], [], nil) }
    }

    /// What the search for Cuts has found so far. It is no step: the new Cuts are in every one, and undo never removes
    /// them. A gesture goes on.
    ///
    /// The index of a Shot may change with this. So `change` of a gesture finds its Shot by the frame it starts with.
    public mutating func add(_ news: FoundShots) { spread(project.adding(news)) }

    /// - Parameter cuts: the first frame of every new Shot in the whole Range.
    public mutating func finishSearch(cuts: [Int]) { spread(project.finishing(cuts: cuts)) }

    private mutating func spread(_ change: (ShotList) -> ShotList) {
        gestureStart = gestureStart.map(change)
        let now = gestureStart ?? project.shots
        (past, future) = (Self.steps(past.map(change), to: now), Self.steps(future.map(change), to: now))
    }

    /// Without those that do nothing any more, because the user had split a Shot where the search has found the Cut now.
    private static func steps(_ lists: [ShotList], to now: ShotList) -> [ShotList] {
        zip(lists, lists.dropFirst() + [now]).filter { $0 != $1 }.map(\.0)
    }
}
