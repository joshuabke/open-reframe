// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// Shots that belong together, with the name they have on screen.
public struct ShotGroup: Equatable, Sendable, Identifiable {
    /// 0 is A.
    public let number: Int
    /// The first frames of its Shots, in order.
    public let shots: [Int]

    public init(number: Int, shots: [Int]) { (self.number, self.shots) = (number, shots) }

    public var id: Int { number }

    /// "A" to "Z", then "AA".
    public var letter: String {
        let last = String(UnicodeScalar(UInt8(65 + number % 26)))
        return number < 26 ? last : ShotGroup(number: number / 26 - 1, shots: []).letter + last
    }
}

/// Remembers which Group is which as long as a Project is open: nobody finds his way if B becomes A because a Cut was found or
/// a Shot was moved. They are not stored, the next time the Group with the earliest Shot is A again.
public struct GroupNumbers: Sendable {
    /// What was in each of them last, also in one that is gone. Undo may bring it back.
    private var known: [Set<Int>] = []

    public init() {}

    /// A Group keeps the number of the one with which it shares the most Shots. New ones come last.
    public mutating func number(_ groups: [[Int]]) -> [ShotGroup] {
        var pairs = groups.indices.flatMap { group in
            known.indices.map { (group: group, number: $0, shared: known[$0].intersection(groups[group]).count) }
        }
        pairs = pairs.filter { $0.shared > 0 }.sorted { ($1.shared, $0.number, $0.group) < ($0.shared, $1.number, $1.group) }
        var numbers: [Int: Int] = [:], taken: Set<Int> = []
        for pair in pairs where numbers[pair.group] == nil && !taken.contains(pair.number) {
            numbers[pair.group] = pair.number
            taken.insert(pair.number)
        }
        return groups.enumerated().map { index, shots in
            let number = numbers[index] ?? known.count
            if number == known.count { known.append(Set(shots)) } else { known[number] = Set(shots) }
            return ShotGroup(number: number, shots: shots)
        }.sorted { $0.number < $1.number }
    }
}

/// Where the user puts Shots.
public enum GroupTarget: Hashable, Sendable {
    /// The Group of the Shot that starts at this frame.
    case group(of: Int)
    case new, none
}

extension ShotList {
    /// Puts Shots into another Group. Nothing about their Crops changes.
    ///
    /// The user corrects what he sees, so what he sees in the Groups he touches is written down in all their Shots. Otherwise
    /// one that is taken out could take others with it that were only there because of it.
    /// - Parameter picked: the first frames of the Shots.
    /// - Parameter groups: as they are now, see `groups`.
    public func regrouped(_ picked: Set<Int>, to target: GroupTarget, in groups: [[Int]]) -> ShotList {
        var goal: [Int]?
        if case .group(let start) = target {
            guard let group = groups.first(where: { $0.contains(start) }), !picked.isSubset(of: group) else { return self }
            goal = group
        }
        var placed: [Int: Int] = [:]
        var free = (compactMap(\.group).max() ?? Shot.noGroup) + 1
        var place = target == .none ? Shot.noGroup : free
        if target == .new { free += 1 }
        for group in groups where group == goal || !picked.isDisjoint(with: group) {
            let own = group.lazy.compactMap { self.index(at: $0) }.compactMap { self[$0].group }.first { $0 != Shot.noGroup }
            for shot in group { placed[shot] = own ?? free }
            if group == goal { place = own ?? free }
            if own == nil { free += 1 }
        }
        for shot in picked { placed[shot] = place }
        return placing(placed)
    }

    /// Which Shots a tap on one of them picks: the whole Group without those that were changed by hand, but always the one
    /// that was tapped. If all of them were changed by hand, for example together, all of them.
    public func picked(byTapping shot: Int, in group: [Int]) -> Set<Int> {
        let untouched = group.filter { start in index(at: start).map { !self[$0].isChangedByHand } ?? false }
        return untouched.isEmpty ? Set(group) : Set(untouched + [shot])
    }
}
