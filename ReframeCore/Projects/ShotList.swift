// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// The Shots of a Project. They follow each other without a gap and cover the whole Range, at any time: there is no way
/// to make or read a list that does not.
///
/// Every edit is a function that returns a new list. One that changes nothing returns an equal list. A gesture always
/// starts from the list it began with, as in `Framing`.
public struct ShotList: Equatable, Sendable {
    private var shots: [Shot]

    /// One Shot between every two Cuts, in Manual with the largest Crop in the centre. Cuts outside the Range do not count.
    public init(range: Range<Int>, cuts: [Int]) {
        precondition(!range.isEmpty)
        shots = Self.tiles(range, cuts).map(Shot.init)
    }

    /// The frames all Shots cover together.
    public var range: Range<Int> { shots[0].start ..< shots[shots.count - 1].end }

    /// The Shot this frame belongs to.
    public func index(at frame: Int) -> Int? {
        range.contains(frame) ? shots.partitioningIndex { $0.end > frame } : nil
    }

    /// The Shot with exactly these frames.
    public func index(of frames: Range<Int>) -> Int? {
        index(at: frames.lowerBound).flatMap { shots[$0].frames == frames ? $0 : nil }
    }

    /// The Shot to look at after undo or redo: the one at `frame` if it is among those that are not the same in `old`,
    /// otherwise the first of them. Nil if all are the same.
    public func changedShot(since old: ShotList, near frame: Int) -> Int? {
        let isChanged = { (shot: Shot) in old.index(at: shot.start).map { old[$0] != shot } ?? true }
        if let index = index(at: frame), isChanged(shots[index]) { return index }
        return shots.firstIndex(where: isChanged)
    }

    private static func tiles(_ range: Range<Int>, _ cuts: [Int]) -> [Range<Int>] {
        let starts = Set(cuts.filter(range.contains) + [range.lowerBound]).sorted()
        return zip(starts, starts.dropFirst() + [range.upperBound]).map { $0 ..< $1 }
    }
}

extension ShotList: RandomAccessCollection {
    public var startIndex: Int { 0 }
    public var endIndex: Int { shots.count }
    public subscript(index: Int) -> Shot { shots[index] }
}

// MARK: Cuts

extension ShotList {
    /// A Shot cannot be split where it starts.
    public func canSplit(at frame: Int) -> Bool { index(at: frame).map { shots[$0].start < frame } ?? false }

    /// A new Shot begins at `frame`. Both keep the Framing.
    public func split(at frame: Int) -> ShotList {
        guard canSplit(at: frame), let index = index(at: frame) else { return self }
        var result = self
        var second = shots[index]
        second.start = frame
        result.shots[index].end = frame
        result.shots.insert(second, at: index + 1)
        return result
    }

    /// The first of the two decides how the new Shot looks.
    public func joinedWithNext(_ index: Int) -> ShotList {
        guard index >= 0, index + 1 < shots.count else { return self }
        var result = self
        let next = result.shots.remove(at: index + 1)
        result.shots[index].end = next.end
        return result
    }

    public func joinedWithPrevious(_ index: Int) -> ShotList { joinedWithNext(index - 1) }

    /// The list for another Range or for new Cuts. Shots within `kept` stay as they are, cut off at its ends; a Cut
    /// there was found already, and the user may have removed it. Everything else is made from `cuts`. A Shot that
    /// reaches out of `kept` keeps its Framing.
    func fitted(to range: Range<Int>, keeping kept: Range<Int>?, cuts: [Int]) -> ShotList {
        guard let kept else { return ShotList(range: range, cuts: cuts) }
        let isInside = { (frame: Int) in kept.lowerBound < frame && frame < kept.upperBound }
        let starts = cuts.filter { !isInside($0) } + shots.map(\.start).filter(isInside)
        var result = self
        result.shots = Self.tiles(range, starts).map { frames in
            let known = frames.clamped(to: kept)
            guard !known.isEmpty, let index = index(at: known.lowerBound) else { return Shot(frames) }
            var shot = shots[index]
            (shot.start, shot.end) = (frames.lowerBound, frames.upperBound)
            return shot
        }
        return result
    }
}

// MARK: One Shot

extension ShotList {
    /// Marks the Shot as changed by hand if the change does something.
    private func changed(_ index: Int, _ change: (inout Shot) -> Void) -> ShotList {
        guard shots.indices.contains(index) else { return self }
        var result = self
        change(&result.shots[index])
        if result.shots[index] != shots[index] { result.shots[index].isChangedByHand = true }
        return result
    }

    /// Moves the Crop by a share of the displayed picture, in Movement both ends or the selected one. What the fingers
    /// change in Autoframe goes on in Manual, and the suggestion stays as it was.
    public func dragged(_ index: Int, x: Double, y: Double, of end: Framing.End? = nil, with formula: CropFormula) -> ShotList {
        changed(index) { $0.touch(end) { $0.dragged(x: x, y: y, of: $1, with: formula) } }
    }

    public func zoomed(_ index: Int, to value: Double, of end: Framing.End? = nil) -> ShotList {
        changed(index) { $0.touch(end) { $0.zoomed(to: value, of: $1) } }
    }

    /// Two fingers, `scale` times as far apart as in the beginning.
    public func pinched(_ index: Int, by scale: Double, of end: Framing.End? = nil) -> ShotList {
        changed(index) { $0.touch(end) { $0.pinched(by: scale, of: $1) } }
    }

    /// Gives a Mode its Framing and makes it the active one. Without a Movement both ends are the start.
    public func withFraming(_ framing: Framing, in mode: Mode, at index: Int) -> ShotList {
        precondition(framing.isValid)
        return changed(index) { $0.set(framing, in: mode, unknown: $0.unknown(in: mode)) }
    }

    /// Every Mode comes back with the Framing it had. A Mode that never had one needs `withFraming` first.
    public func withMode(_ mode: Mode, at index: Int) -> ShotList {
        changed(index) { if $0.framing(in: mode) != nil { $0.mode = mode } }
    }

    /// Mode and Crop of the Shot before.
    public func likePrevious(_ index: Int) -> ShotList {
        shots.indices.contains(index) ? like(index - 1, for: [shots[index].frames]) : self
    }

    /// Gives other Shots Mode and Crop of this one, as if each had been changed by hand. Its suggestion belongs to its own
    /// pictures, so Autoframe becomes Manual.
    /// - Parameter others: their frames. Those that no longer exist do not count.
    public func like(_ index: Int, for others: [Range<Int>]) -> ShotList {
        guard shots.indices.contains(index) else { return self }
        let one = shots[index]
        return others.reduce(self) { list, frames in
            guard let other = list.index(of: frames), other != index else { return list }
            return list.changed(other) { $0.set(one.framing, in: one.mode == .autoframe ? .manual : one.mode, unknown: one.unknown(in: one.mode)) }
        }
    }

    /// Back to Manual with the largest Crop in the centre, as after the search for Cuts: "All Shots" moves it again.
    public func centred(_ index: Int) -> ShotList {
        guard shots.indices.contains(index) else { return self }
        var result = self
        result.shots[index].set(.centred, in: .manual, unknown: nil)
        result.shots[index].isChangedByHand = false
        return result
    }
}

// MARK: All Shots

extension ShotList {
    /// Shots that were changed one by one stay, and nothing here sets that mark.
    private func allChanged(_ change: (inout Shot) -> Void) -> ShotList {
        var result = self
        for index in shots.indices where !shots[index].isChangedByHand { change(&result.shots[index]) }
        return result
    }

    /// By the same amount, but every Crop stops at the edge.
    public func allDragged(x: Double, y: Double, with formula: CropFormula) -> ShotList {
        allChanged { $0.touch(nil) { $0.dragged(x: x, y: y, of: $1, with: formula) } }
    }

    /// The zoom a gesture for all Shots starts with: that of the Shot on screen, so that its picture does not jump, or of
    /// another one if it was changed alone. Nil if all were.
    public func zoomOfAll(seenAt index: Int) -> Double? {
        let seen = shots.indices.contains(index) && !shots[index].isChangedByHand ? shots[index] : shots.first { !$0.isChangedByHand }
        return seen?.framing.zoom
    }

    /// One Zoom Factor for all.
    public func allZoomed(to value: Double) -> ShotList {
        allChanged { $0.touch(nil) { $0.zoomed(to: value, of: $1) } }
    }

    /// Two fingers for all Shots. As long as they do not zoom, every Shot keeps the Zoom Factor it has.
    /// - Parameter index: the Shot on screen.
    public func allPinched(by scale: Double, seenAt index: Int) -> ShotList {
        guard scale != 1, let zoom = zoomOfAll(seenAt: index) else { return self }
        return allZoomed(to: zoom * scale)
    }

    /// What "All Shots" shows as its Mode. Autoframe leaves Shots without a Subject in Manual, so one is enough.
    public var modeOfAll: Mode { contains { $0.mode == .autoframe && !$0.isChangedByHand } ? .autoframe : .manual }

    /// Only Shots that have a Framing for this Mode.
    public func allWithMode(_ mode: Mode) -> ShotList {
        allChanged { if $0.framing(in: mode) != nil { $0.mode = mode } }
    }
}

// MARK: Suggestions

extension ShotList {
    /// The Shots Autoframe may change when it runs for all.
    public var forAutoframe: [Range<Int>] { filter { !$0.isChangedByHand }.map(\.frames) }

    /// Switches the Shots to Autoframe, in one step. Whatever the user does while Autoframe is at work comes first: a Shot
    /// that is no longer as it was stays, and so does one that was changed by hand before.
    /// A Shot without a Subject keeps its Mode and its Crop, and loses what an earlier suggestion said about it.
    /// - Parameter start: the Shots as they were when Autoframe began.
    /// - Parameter asked: the Shot for which the user asked for a suggestion. It gets it even if it was changed by hand.
    public func withSuggestions(_ found: AutoframeResult, since start: ShotList, asked: Range<Int>? = nil) -> ShotList {
        var result = self
        let change = { (frames: Range<Int>, change: (inout Shot) -> Void) in
            guard let index = index(of: frames), let before = start.index(of: frames), start[before] == shots[index],
                  !shots[index].isChangedByHand || frames == asked else { return }
            change(&result.shots[index])
        }
        for suggestion in found.suggestions { change(suggestion.shot) { $0.suggest(suggestion) } }
        for shot in found.withoutSubject { change(shot) { $0.forgetSuggestion() } }
        return result
    }

    /// How many of the Shots in which a run found no Subject are still there and still as Autoframe left them. The user may
    /// have split, joined or changed them, and as long as Cuts are searched the last one grows.
    public func countWithoutSubject(_ found: [Range<Int>]) -> Int {
        found.count { index(of: $0).map { shots[$0].mode != .autoframe && !shots[$0].isChangedByHand } ?? false }
    }
}

extension Shot {
    /// What fingers do. A still Shot has no ends to select.
    fileprivate mutating func touch(_ end: Framing.End?, _ change: (Framing, Framing.End?) -> Framing) {
        let result = change(framing, mode == .movement ? end : nil)
        // A view without a size gives shifts that are no numbers.
        guard result != framing, result.isValid else { return }
        set(result, in: mode == .autoframe ? .manual : mode, unknown: unknown(in: mode))
    }
}

// MARK: Storage

extension ShotList: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        shots = try container.decode([Shot].self)
        guard let first = shots.first, first.start >= 0, shots.allSatisfy({ $0.start < $0.end }),
              zip(shots, shots.dropFirst()).allSatisfy({ $0.end == $1.start }) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Shots with a gap")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(shots)
    }

    /// What another version stored in every Shot.
    var unknown: [JSONValue] {
        get { shots.map { .object($0.unknown) } }
        set { for (index, value) in zip(shots.indices, newValue) { shots[index].unknown = value.members ?? [:] } }
    }
}
