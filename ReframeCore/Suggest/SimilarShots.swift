// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// What a Shot looks like, from its middle picture.
public struct ShotLook: Equatable, Sendable {
    public let shot: Range<Int>
    let values: [Float]

    /// 0 for the same picture, around 1 for pictures that have nothing in common.
    public func distance(to other: ShotLook) -> Double {
        Double(zip(values, other.values).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }).squareRoot()
    }
}

extension Autoframe {
    /// Looks at the middle picture of each Shot.
    /// - Parameter progress: gets the number of Shots that are done, after every Shot.
    public func looks(of shots: [Range<Int>], progress: @Sendable (Int) -> Void = { _ in }) async throws -> [ShotLook] {
        var pictures = ProxyPictures(proxy: proxy, range: range, rate: formula.rate)
        let study = PictureStudy()
        var looks: [ShotLook] = []
        for shot in shots {
            try await pictures.visit([shot.lowerBound + shot.count / 2]) { _, frame, turn in
                looks.append(ShotLook(shot: shot, values: try await study.look(frame, turn: turn)))
            }
            progress(looks.count)
        }
        return looks
    }
}

/// How far apart the looks of all Shots are, two by two. The app keeps this as long as a Project is open, and adds only what
/// is new: with hundreds of Shots it is too much to do it again for every Cut.
public struct LookDistances: Sendable {
    private var looks: [ShotLook] = []
    private var rows: [Range<Int>: Int] = [:]
    /// Row after row. Each has the distances to all looks before it.
    private var values: [Float] = []

    public init(_ looks: [ShotLook] = []) { add(looks) }

    /// Whether this Shot has been looked at. One with other frames is another Shot.
    public func contains(_ shot: Range<Int>) -> Bool { rows[shot] != nil }

    /// Not for the main actor.
    public mutating func add(_ new: [ShotLook]) {
        for look in new where rows[look.shot] == nil {
            values += looks.map { Float(look.distance(to: $0)) }
            rows[look.shot] = looks.count
            looks.append(look)
        }
    }

    fileprivate func row(of shot: Range<Int>) -> Int? { rows[shot] }

    fileprivate func distance(_ one: Int, _ other: Int) -> Float {
        let (low, high) = (min(one, other), max(one, other))
        return low == high ? 0 : values[high * (high - 1) / 2 + low]
    }
}

/// A Shot that may be from the same camera, for "apply to similar Shots".
public struct SimilarShot: Equatable, Sendable {
    public var shot: Range<Int>
    public var distance: Double
    /// Those that were changed by hand are offered, but the user has to pick them.
    public var isSelected: Bool

    /// Further apart is not the same camera any more.
    static let furthest = 0.55
}

extension ShotList {
    /// The other Shots of the same Group, those that look most like this one first.
    public func similar(to index: Int, _ distances: LookDistances) -> [SimilarShot] {
        let own = self[index]
        guard let row = distances.row(of: own.frames), let group = groups(distances).first(where: { $0.contains(own.start) }) else { return [] }
        return group.compactMap { self.index(at: $0) }.filter { $0 != index }.map { other in
            // The user may have put one here that nobody has looked at yet.
            let distance = distances.row(of: self[other].frames).map { Double(distances.distance(row, $0)) } ?? 1
            return SimilarShot(shot: self[other].frames, distance: distance, isSelected: !self[other].isChangedByHand)
        }.sorted { ($0.distance, $0.shot.lowerBound) < ($1.distance, $1.shot.lowerBound) }
    }

    /// The Groups: Shots that look alike, or that the user has put together. Each is the first frames of its Shots in order,
    /// and the Group with the earliest Shot comes first. A Shot alone is none.
    ///
    /// Those the user has placed come first. Then one Shot after the other joins the Group in which it looks like at least
    /// half of the Shots. So a Shot that is found later never changes where the ones before it are.
    public func groups(_ distances: LookDistances) -> [[Int]] {
        parts(distances).filter { $0.count > 1 }.map { $0.map { self[$0].start }.sorted() }.sorted { $0[0] < $1[0] }
    }

    /// The same with those that are alone, by their indices. The ones the user has placed come first in each of them. Shots that
    /// belong to none, or that nobody has looked at yet, are in no part.
    func parts(_ distances: LookDistances) -> [[Int]] {
        let rows = map { distances.row(of: $0.frames) }
        let placed = Dictionary(grouping: indices.filter { (self[$0].group ?? Shot.noGroup) != Shot.noGroup }) { self[$0].group }
        var groups = placed.values.sorted { $0[0] < $1[0] }
        for index in indices where self[index].group == nil {
            guard let row = rows[index] else { continue }
            var closest: (group: Int, distance: Float)?
            for (number, members) in groups.enumerated() {
                let all = members.compactMap { rows[$0] }.map { distances.distance(row, $0) }
                guard let least = all.min(), all.count(where: { Double($0) <= SimilarShot.furthest }) * 2 >= all.count,
                      Double(least) <= SimilarShot.furthest, least < closest?.distance ?? .infinity else { continue }
                closest = (number, least)
            }
            if let closest { groups[closest.group].append(index) } else { groups.append([index]) }
        }
        return groups
    }
}
