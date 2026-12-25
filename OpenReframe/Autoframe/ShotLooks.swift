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

    private unowned let project: OpenProject
    @ObservationIgnored private var looks: [Range<Int>: ShotLook] = [:]

    init(_ project: OpenProject) { self.project = project }

    /// The Shots that look like the one that starts at this frame, the closest first. One whose end is not found yet is not
    /// among them: it would be another one by the time the user has picked it.
    func similar(to start: Int) async throws -> [SimilarShot] {
        let project = project
        while true {
            let shots = project.project.shots
            guard let own = shots.index(at: start) else { return [] }
            let wanted = shots.map(\.frames).filter { $0 == shots[own].frames || !project.isOpen($0) }
            let missing = wanted.filter { looks[$0] == nil }
            (done, count) = (wanted.count - missing.count, wanted.count)
            guard !missing.isEmpty else { return shots.similar(to: own, wanted.compactMap { looks[$0] }) }
            // A few at a time, so that nothing is lost if the sheet is closed.
            for look in try await project.autoframe.looks(of: Array(missing.prefix(8))) { looks[look.shot] = look }
            try Task.checkCancellation()
        }
    }
}
