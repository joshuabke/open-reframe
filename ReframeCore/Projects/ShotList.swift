// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// The Shots of a Project. They follow each other without a gap and cover the whole Range, at any time: there is no way
/// to make or read a list that does not.
///
/// Every edit is a function that returns a new list. One that changes nothing returns an equal list. A gesture always
/// starts from the list it began with, as in `Framing`.
///
/// While the search for Cuts is running, the elements are the Shots it has found so far. The last one is open: it goes
/// on until the next Cut is found. What lies behind it, the rest, has no Shots yet. It cannot be changed by itself, but
/// everything for all Shots changes it too.
public struct ShotList: Equatable, Sendable {
    /// Never empty: before anything has been searched, it is the first part of the rest.
    private var shots: [Shot]
    /// Unsearched frames, and between them Shots from an earlier search in another Range.
    private var rest: [Shot] = []

    /// One Shot between every two Cuts, in Manual with the largest Crop in the centre. Cuts outside the Range do not count.
    public init(range: Range<Int>, cuts: [Int]) {
        precondition(!range.isEmpty)
        let starts = Set(cuts.filter(range.contains) + [range.lowerBound]).sorted()
        shots = zip(starts, starts.dropFirst() + [range.upperBound]).map { Shot($0 ..< $1) }
    }

    /// Before the search for Cuts.
    init(unsearched range: Range<Int>) {
        precondition(!range.isEmpty)
        shots = [Shot(unsearched: range)]
    }

    private var all: [Shot] {
        get { shots + rest }
        set {
            let end = newValue[0].isUnsearched ? 1 : newValue.firstIndex(where: \.isUnsearched) ?? newValue.count
            (shots, rest) = (Array(newValue[..<end]), Array(newValue[end...]))
        }
    }

    /// The Range: the frames of all Shots and of the rest.
    public var range: Range<Int> { shots[0].start ..< (rest.last ?? shots[shots.count - 1]).end }

    /// The frames of the Shots that are there. The search for Cuts has been everywhere if this is the Range.
    public var found: Range<Int> { shots[0].start ..< (shots[0].isUnsearched ? shots[0].start : shots[shots.count - 1].end) }

    /// The Shot this frame belongs to. Nil outside the Range and in the rest.
    public func index(at frame: Int) -> Int? {
        shots[0].start <= frame && frame < shots[shots.count - 1].end ? shots.partitioningIndex { $0.end > frame } : nil
    }

    /// The Shot at a frame, or what stands for it in the rest. Outside the Range the nearest one.
    func look(at frame: Int) -> Shot {
        let list = frame < shots[shots.count - 1].end || rest.isEmpty ? shots : rest
        return list[Swift.min(list.partitioningIndex { $0.end > frame }, list.count - 1)]
    }

    /// The Shot with exactly these frames.
    public func index(of frames: Range<Int>) -> Int? {
        index(at: frames.lowerBound).flatMap { shots[$0].frames == frames ? $0 : nil }
    }

    /// The Shot to look at after undo or redo: the one at `frame` if it is among those that are not the same in `old`,
    /// otherwise the first of them. Nil if all are the same, or only in other Groups: a Shot does not show that.
    public func changedShot(since old: ShotList, near frame: Int) -> Int? {
        let isChanged = { (shot: Shot) in old.index(at: shot.start).map { !old[$0].isFramed(like: shot) } ?? true }
        if let index = index(at: frame), isChanged(shots[index]) { return index }
        return shots.firstIndex(where: isChanged)
    }

    /// How many Shots have another Crop or Mode than in `old`. Cuts that were found since then do not count.
    public func countChanged(since old: ShotList) -> Int {
        count { shot in old.index(at: shot.start).map { !old[$0].with(shot.frames).isFramed(like: shot) } ?? false }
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
    public func canSplit(at frame: Int) -> Bool { index(at: frame).map { shots[$0].start < frame && !shots[$0].isUnsearched } ?? false }

    /// A new Shot begins at `frame`. Both keep the Framing and the Group. If it was alone there, only the first one does: whether
    /// they belong together is for their looks to say.
    public func split(at frame: Int) -> ShotList {
        guard canSplit(at: frame), let index = index(at: frame) else { return self }
        var result = self
        var second = shots[index]
        second.start = frame
        if let group = second.group, group != Shot.noGroup, all.count(where: { $0.group == group }) == 1 { second.group = nil }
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
}

// MARK: The search for Cuts

extension ShotList {
    /// The list for another Range. Shots stay as they are, cut off at its ends. The rest is what is new.
    func fitted(to range: Range<Int>) -> ShotList {
        var tiles = all.compactMap { shot in
            let frames = shot.frames.clamped(to: range)
            return frames.isEmpty ? nil : shot.with(frames)
        }
        let new = newShot(unsearched: true)
        if let first = tiles.first, let last = tiles.last {
            if range.lowerBound < first.start {
                if first.isUnsearched { tiles[0].start = range.lowerBound } else { tiles.insert(new.with(range.lowerBound ..< first.start), at: 0) }
            }
            if last.end < range.upperBound {
                if last.isUnsearched { tiles[tiles.count - 1].end = range.upperBound } else { tiles.append(new.with(last.end ..< range.upperBound)) }
            }
        } else {
            tiles = [new.with(range)]
        }
        var result = self
        result.all = tiles
        return result
    }

    /// The list after the search went on. No Shot loses its Framing: what starts at a new Cut looks like the rest, also
    /// if the Cut lies in a Shot that is there already, and what is new before the first Cut goes on with the last Shot.
    /// - Parameter cuts: only new ones, in order.
    /// - Parameter end: the search has been up to here.
    /// - Parameter settled: no Cut before this frame can still be found.
    func adding(_ cuts: [Int], upTo end: Int, settled: Int) -> ShotList {
        let (tiles, new) = (all, newShot(unsearched: false))
        var result: [Shot] = []
        for (index, tile) in tiles.enumerated() {
            var known = tile.frames
            if tile.isUnsearched {
                // Shots of an earlier search follow. Whether there is a Cut before them has to be certain, so a frame stays.
                let isOpen = index + 1 < tiles.count && settled <= tile.end
                known = tile.start ..< Swift.max(tile.start, Swift.min(end, isOpen ? tile.end - 1 : tile.end))
            }
            if !known.isEmpty {
                var shot = tile.with(known)
                shot.isUnsearched = false
                let first = cuts.partitioningIndex { $0 >= known.lowerBound }
                let isCut = first < cuts.count && cuts[first] == known.lowerBound
                // Between two Shots that are there already nothing changes.
                let isBorder = index == 0 || !tile.isUnsearched && !tiles[index - 1].isUnsearched
                if let last = result.last, !last.isUnsearched, !isCut, !isBorder, tile.isUnsearched || !(last.isChangedByHand && shot.isChangedByHand) {
                    // The one the user has changed decides, otherwise the one that was there before.
                    let look = tile.isUnsearched || last.isChangedByHand ? last : shot
                    var longer = look.with(last.start ..< shot.end)
                    longer.forgetMovement()
                    result[result.count - 1] = longer
                } else {
                    result.append(shot)
                }
                for cut in cuts[(isCut ? first + 1 : first)...].prefix(while: { $0 < known.upperBound }) {
                    result[result.count - 1].end = cut
                    result.append(new.with(cut ..< known.upperBound))
                }
            }
            if known.upperBound < tile.end { result.append(tile.with(known.upperBound ..< tile.end)) }
        }
        var list = self
        list.all = result
        return list
    }

    /// As new Shots look: in the centre, or where "All Shots" has put the rest.
    private func newShot(unsearched: Bool) -> Shot {
        var shot = shots[0].isUnsearched ? shots[0] : rest.first ?? Shot(range)
        shot.isUnsearched = unsearched
        return shot
    }

    /// For a file that does not say where the search has been, from before a search could be edited.
    func marked(searched: [Range<Int>]) -> ShotList {
        guard !all.contains(where: \.isUnsearched) else { return self }
        var result = self
        result.all = all.map { shot in
            var shot = shot
            shot.isUnsearched = !searched.contains { !$0.clamped(to: shot.frames).isEmpty }
            return shot
        }
        return result
    }

    /// Without a rest.
    func allFound() -> ShotList {
        var result = self
        result.all = all.map { shot in
            var shot = shot
            shot.isUnsearched = false
            return shot
        }
        return result
    }
}

extension Shot {
    fileprivate init(unsearched frames: Range<Int>) {
        self.init(frames)
        isUnsearched = true
    }

    fileprivate func with(_ frames: Range<Int>) -> Shot {
        var shot = self
        (shot.start, shot.end) = (frames.lowerBound, frames.upperBound)
        return shot
    }
}

// MARK: One Shot

extension ShotList {
    /// Marks the Shot as changed by hand if the change does something.
    private func changed(_ index: Int, _ change: (inout Shot) -> Void) -> ShotList {
        guard shots.indices.contains(index), !shots[index].isUnsearched else { return self }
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
    public func likePrevious(_ index: Int, with formula: CropFormula) -> ShotList {
        shots.indices.contains(index) ? like(index - 1, for: [shots[index].frames], with: formula) : self
    }

    /// Gives other Shots Mode and Crop of this one, as if each had been changed by hand. Its suggestion belongs to its own
    /// pictures, so Autoframe becomes Manual. A Movement starts and ends as long after the first frame as in this one.
    /// - Parameter others: their frames. Those that no longer exist do not count.
    public func like(_ index: Int, for others: [Range<Int>], with formula: CropFormula) -> ShotList {
        guard shots.indices.contains(index) else { return self }
        let one = shots[index]
        return others.reduce(self) { list, frames in
            guard let other = list.index(of: frames), other != index else { return list }
            var framing = one.framing
            framing.timing = framing.timing.moved(from: one.frames, to: frames, with: formula)
            return list.changed(other) { $0.set(framing, in: one.mode == .autoframe ? .manual : one.mode, unknown: one.unknown(in: one.mode)) }
        }
    }

    /// Back to Manual with the largest Crop in the centre, as after the search for Cuts: "All Shots" moves it again.
    public func centred(_ index: Int) -> ShotList {
        guard shots.indices.contains(index), !shots[index].isUnsearched else { return self }
        var result = self
        result.shots[index].centre()
        return result
    }
}

// MARK: Movement

extension ShotList {
    /// Switches the Shot to Movement. The one it has kept comes back. Without one it begins at the present Crop, and both ends
    /// are a little apart. A suggested one is the user's own from now on, so no other suggestion takes it away.
    public func withMovement(at index: Int, with formula: CropFormula) -> ShotList {
        changed(index) { shot in
            if shot.framing(in: .movement) == nil { shot.set(shot.framing.movement(in: shot.count, with: formula), in: .movement, unknown: nil) }
            (shot.mode, shot.isMovementSuggested) = (.movement, false)
        }
    }

    /// A Movement that was found after the Shot had been switched to one. Whatever the user has done with the Shot meanwhile
    /// comes first. With an open `ProjectEditor` this goes through `complete`.
    /// - Parameter start: the Shots right after they were switched.
    public func withMovement(_ found: CropPath, for shot: Range<Int>, since start: ShotList) -> ShotList {
        guard let index = index(of: shot), let before = start.index(of: shot), start[before].isFramed(like: shots[index]), shots[index].mode == .movement else { return self }
        return changed(index) { $0.set(Framing(path: found), in: .movement, unknown: nil) }
    }

    /// Start and end change places. Their times stay.
    public func reversed(_ index: Int) -> ShotList { moved(index) { $0.reversed } }

    /// The Movement starts or ends at this frame, see `Framing.timed`.
    public func timed(_ index: Int, _ end: Framing.End, at frame: Int, with formula: CropFormula) -> ShotList {
        guard shots.indices.contains(index) else { return self }
        let (frames, isOpen) = (shots[index].frames, index == shots.count - 1 && !rest.isEmpty)
        return moved(index) { $0.timed(end, at: frame, in: frames, isOpen: isOpen, with: formula) }
    }

    public func withCurve(_ curve: MovementTiming.Curve, at index: Int) -> ShotList {
        moved(index) {
            var framing = $0
            framing.timing.curve = curve
            return framing
        }
    }

    /// Changes the Movement of a Shot, if that is its Mode.
    private func moved(_ index: Int, _ change: (Framing) -> Framing) -> ShotList {
        changed(index) { if $0.mode == .movement { $0.set(change($0.framing), in: .movement, unknown: $0.unknown(in: .movement)) } }
    }
}

// MARK: Several Shots

extension ShotList {
    /// Changes each of these Shots by the same function, as if one after the other had been changed by hand. A Shot that is no
    /// longer there does not count.
    /// - Parameter picked: their first frames.
    public func each(_ picked: Set<Int>, _ edit: (ShotList, Int) -> ShotList) -> ShotList {
        shots.indices.filter { picked.contains(shots[$0].start) }.reduce(self, edit)
    }

    /// A number no Shot has, not even one from an earlier search that is out of sight.
    var freeGroup: Int { (all.compactMap(\.group).max() ?? Shot.noGroup) + 1 }

    /// Writes down which Group they are in, and nothing else.
    /// - Parameter groups: by the first frame of the Shot.
    func placing(_ groups: [Int: Int]) -> ShotList {
        var result = self
        for index in shots.indices where !shots[index].isUnsearched { result.shots[index].group = groups[shots[index].start] ?? shots[index].group }
        return result
    }
}

// MARK: All Shots

extension ShotList {
    /// Shots that were changed one by one stay, and nothing here sets that mark. The rest takes part, so Shots that are
    /// found later are no exception.
    private func allChanged(_ change: (inout Shot) -> Void) -> ShotList {
        var result = self
        for index in shots.indices where !shots[index].isChangedByHand { change(&result.shots[index]) }
        for index in rest.indices where !rest[index].isChangedByHand { change(&result.rest[index]) }
        return result
    }

    /// By the same amount, but every Crop stops at the edge.
    public func allDragged(x: Double, y: Double, with formula: CropFormula) -> ShotList {
        allChanged { $0.touch(nil) { $0.dragged(x: x, y: y, of: $1, with: formula) } }
    }

    /// The Shot that leads a gesture for all Shots: the one under the finger, so that its picture follows the finger and
    /// does not jump, or another one if it was changed alone. Nil if all were.
    public func leader(seenAt frame: Int) -> Shot? {
        let seen = look(at: frame)
        return seen.isChangedByHand ? all.first { !$0.isChangedByHand } : seen
    }

    /// The zoom a gesture for all Shots starts with.
    public func zoomOfAll(seenAt frame: Int) -> Double? { leader(seenAt: frame)?.framing.zoom }

    /// One Zoom Factor for all.
    public func allZoomed(to value: Double) -> ShotList {
        allChanged { $0.touch(nil) { $0.zoomed(to: value, of: $1) } }
    }

    /// Back to the centre, see `centred`.
    public func allCentred() -> ShotList { allChanged { $0.centre() } }

    /// Two fingers for all Shots. As long as they do not zoom, every Shot keeps the Zoom Factor it has.
    /// - Parameter frame: of the Shot under the finger when the gesture began.
    public func allPinched(by scale: Double, seenAt frame: Int) -> ShotList {
        guard scale != 1, let zoom = zoomOfAll(seenAt: frame) else { return self }
        return allZoomed(to: zoom * scale)
    }
}

// MARK: The bar of the whole video

extension ShotList {
    /// Where the Cuts lie on a bar that stands for the whole Range. None if they were closer than `distance` on average:
    /// then the bar would be nothing but marks. A single short Shot does not take the marks away from all others.
    /// - Parameter length: of the bar, in the unit of the result.
    public func cutMarks(on length: Double, distance: Double = 4) -> [Double] {
        let unit = length / Double(range.count)
        guard Double(found.count) * unit >= distance * Double(shots.count) else { return [] }
        return shots.dropFirst().map { Double($0.start - range.lowerBound) * unit }
    }
}

// MARK: Suggestions

extension ShotList {
    /// The Shots Autoframe may change when it runs for all.
    public var forAutoframe: [Range<Int>] { filter { !$0.isChangedByHand && !$0.isUnsearched }.map(\.frames) }

    /// What Autoframe looks at in those of these Shots that the user has switched alone, for a run for several.
    public func ownAttention(of shots: [Range<Int>]) -> [Range<Int>: Attention] {
        let own = filter { $0.isAttentionOwn && shots.contains($0.frames) }
        return Dictionary(uniqueKeysWithValues: own.compactMap { shot in shot.attention.map { (shot.frames, $0) } })
    }

    /// Switches the Shots to Autoframe, in one step. Whatever the user does while Autoframe is at work comes first: a Shot
    /// that is no longer as it was stays, and so does one that was changed by hand before.
    /// A Shot without a Subject keeps its Mode and its Crop, and loses what an earlier suggestion said about it.
    /// - Parameter start: the Shots as they were when Autoframe began.
    /// - Parameter asked: the Shots for which the user asked for a suggestion. They get it even if they were changed by hand.
    /// - Parameter isSwitch: he has also chosen what to look at in the one he asked for, so from now on it counts as changed by hand. Not if
    ///   nothing was found and it is in another Mode: then there is nothing of that choice to be seen.
    public func withSuggestions(_ found: AutoframeResult, since start: ShotList, asked: [Range<Int>] = [], isSwitch: Bool = false) -> ShotList {
        var result = self
        let change = { (frames: Range<Int>, change: (inout Shot) -> Void) in
            guard let index = index(of: frames), !shots[index].isUnsearched, let before = start.index(of: frames), start[before].isFramed(like: shots[index]),
                  !shots[index].isChangedByHand || asked.contains(frames) else { return }
            change(&result.shots[index])
            if isSwitch, result.shots[index].mode == .autoframe { (result.shots[index].isChangedByHand, result.shots[index].isAttentionOwn) = (true, true) }
        }
        for suggestion in found.suggestions { change(suggestion.shot) { $0.attention = found.attention(in: suggestion.shot); $0.suggest(suggestion) } }
        for shot in found.withoutSubject { change(shot) { $0.forgetSuggestion(found.attention(in: shot)) } }
        return result
    }

    /// How many of the Shots in which a run found no Subject are still there and still as Autoframe left them. The user may
    /// have split, joined or changed them, and as long as Cuts are searched the last one grows.
    public func countWithoutSubject(_ found: [Range<Int>]) -> Int {
        found.count { index(of: $0).map { shots[$0].mode != .autoframe && !shots[$0].isChangedByHand } ?? false }
    }
}

extension Shot {
    fileprivate mutating func centre() {
        set(.centred, in: .manual, unknown: nil)
        (isChangedByHand, isAttentionOwn) = (false, false)
    }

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
        all = shots
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(all)
    }

    /// What another version stored in every Shot.
    var unknown: [JSONValue] {
        get { all.map { .object($0.unknown) } }
        set {
            var changed = all
            for (index, value) in zip(changed.indices, newValue) { changed[index].unknown = value.members ?? [:] }
            all = changed
        }
    }
}
