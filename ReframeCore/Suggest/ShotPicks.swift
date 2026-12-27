// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// Which Shots are picked in the overview, by their first frames. Some may be gone: undo may join what was split.
public struct ShotPicks: Equatable, Sendable {
    /// The one that was picked last comes last.
    public private(set) var shots: [Int] = []
    /// The one that was tapped or moved last, also if the tap has taken it out.
    public private(set) var last: Int?

    /// Only the app has picked it, see `suggest`. Moving it does not change that.
    public private(set) var isSuggested = false

    public init() {}

    /// The app picks a Shot, so that there is something to see. The first tap takes its place: on another Shot that one is picked
    /// alone, on the same one it stays.
    public mutating func suggest(_ shot: Int) { (shots, last, isSuggested) = ([shot], nil, true) }

    /// Puts a Shot in, or takes it out.
    public mutating func tap(_ shot: Int) {
        if isSuggested { clear() }
        if shots.contains(shot) { shots.removeAll { $0 == shot } } else { shots.append(shot) }
        last = shot
    }

    /// Several with one tap.
    /// - Parameter tapped: the one the finger was on, or that stands for them.
    public mutating func pick(_ shots: [Int], tapped: Int) { (self.shots, last, isSuggested) = (shots, tapped, false) }

    /// A finger moves the picked Shots in the picture of this one.
    public mutating func move(at shot: Int) { if shots.contains(shot) { last = shot } }

    public mutating func clear() { self = ShotPicks() }
}
