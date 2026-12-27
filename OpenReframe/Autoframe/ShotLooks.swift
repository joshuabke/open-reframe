// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// What the Shots look like, to find similar ones. It looks only while somebody waits for it, and what it has seen is kept
/// until the Project is closed.
@MainActor @Observable
final class ShotLooks {
    /// Shots that have been looked at, and all of them.
    private(set) var done = 0
    private(set) var count = 1
    @ObservationIgnored private(set) var distances = LookDistances()

    private unowned let project: OpenProject

    init(_ project: OpenProject) { self.project = project }

    /// Looks at all Shots that are new. The Groups grow meanwhile.
    /// - Parameter start: the first frame of a Shot that is needed even if its end is not found yet.
    func complete(with start: Int? = nil) async throws {
        while true {
            let wanted = project.project.comparable(to: start)
            let missing = wanted.filter { !distances.contains($0) }
            (done, count) = (wanted.count - missing.count, wanted.count)
            guard !missing.isEmpty else { return }
            // A few at a time, so that nothing is lost if nobody waits any more.
            let looks = try await project.autoframe().looks(of: Array(missing.prefix(8)))
            // Somebody else may have added some meanwhile. Those are then looked at again.
            distances = await Self.adding(looks, to: distances)
            project.overview.sortOut(isFound: true)
            try Task.checkCancellation()
        }
    }

    nonisolated private static func adding(_ looks: [ShotLook], to distances: LookDistances) async -> LookDistances {
        var distances = distances
        distances.add(looks)
        return distances
    }

    /// The Shots of the same Group as the one that starts at this frame, the closest first, see `Project.comparable`.
    func similar(to start: Int) async throws -> [SimilarShot] {
        guard let shot = project.project.shots.index(at: start).map({ project.project.shots[$0].start }) else { return [] }
        try await complete(with: shot)
        let shots = project.project.shots
        return shots.index(at: start).map { shots.similar(to: $0, distances) } ?? []
    }
}
