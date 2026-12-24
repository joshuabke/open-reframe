// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// What a Shot looks like, from its middle picture. The app keeps the looks of all Shots as long as a Project is open.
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
                try Task.checkCancellation()
                looks.append(ShotLook(shot: shot, values: try await study.look(frame, turn: turn)))
            }
            progress(looks.count)
        }
        return looks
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
    /// The Shots that look like this one, the closest first. Looks of Shots that no longer exist do not count.
    public func similar(to index: Int, _ looks: [ShotLook]) -> [SimilarShot] {
        guard let own = looks.first(where: { $0.shot == self[index].frames }) else { return [] }
        let shots = Dictionary(uniqueKeysWithValues: map { ($0.frames, $0) })
        return looks.compactMap { look -> SimilarShot? in
            guard look.shot != own.shot, let shot = shots[look.shot] else { return nil }
            let distance = own.distance(to: look)
            return distance <= SimilarShot.furthest ? SimilarShot(shot: look.shot, distance: distance, isSelected: !shot.isChangedByHand) : nil
        }.sorted { ($0.distance, $0.shot.lowerBound) < ($1.distance, $1.shot.lowerBound) }
    }
}
