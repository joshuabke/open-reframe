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
    public mutating func edit(_ change: (ShotList) -> ShotList) {
        endGesture()
        gesture(change)
        endGesture()
    }

    /// For every movement of the fingers. `change` always gets the Shots from the beginning of the gesture and applies
    /// the whole way since then. All of it is one step.
    public mutating func gesture(_ change: (ShotList) -> ShotList) {
        let start = gestureStart ?? project.shots
        let result = change(start)
        precondition(result.range == start.range)
        gestureStart = start
        project.shots = result
    }

    public mutating func endGesture() {
        guard let start = gestureStart else { return }
        gestureStart = nil
        guard start != project.shots else { return }
        past = (past + [start]).suffix(Self.mostSteps)
        future = []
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

    /// Everything that is no edit of the Shots: target ratio, Range, the end of the search. If the Shots become others,
    /// the steps so far no longer fit and are dropped.
    public mutating func update(_ change: (inout Project) -> Void) {
        endGesture()
        let shots = project.shots
        change(&project)
        if project.shots != shots { (past, future) = ([], []) }
    }
}
