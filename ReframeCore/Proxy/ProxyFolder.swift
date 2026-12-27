// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Synchronization

/// What a pass was asked for. Pieces made for something else are not continued.
struct ProxyPlan: Codable, Equatable, Sendable {
    /// Version of the method. It goes up with every change that gives other pictures or other Cuts.
    static let version = 5

    var version = Self.version
    var sourceBytes: Int
    var rate: FrameRate
    var first: Int
    var end: Int
    var sensitivity: Double
    /// The films are in HDR, like the Source. Nil and not false for all others, so what is stored about them stays as it was,
    /// and films from before there were any in HDR are not continued in HDR.
    var isHDR: Bool?

    var range: Range<Int> { first ..< end }
}

/// Everything the pass needs to go on after a piece. The state of the last piece holds the whole result.
struct PieceState: Codable, Equatable, Sendable {
    var plan: ProxyPlan
    /// Size of the film of this piece.
    var filmBytes = 0
    /// Frames so far that repeat the picture before them because their own is damaged.
    var replacedFrames = 0
    var search: CutSearch

    /// The first frame of the piece that follows.
    var next: Int { search.next }
}

/// The films and states of a Proxy in one folder, as one pass sees them: `0000.mov`, `0000.json` and so on.
struct ProxyFolder: Sendable {
    static let pieceLength = 300

    let url: URL
    /// In the name of the drafts, so that nobody takes the draft of another pass for his own.
    private let pass = UUID().uuidString

    init(url: URL) { self.url = url }

    func film(_ index: Int) -> URL { url.appendingPathComponent(name(index) + ".mov") }
    /// A film that is still being written.
    func draft(_ index: Int) -> URL { url.appendingPathComponent(name(index) + ".draft-\(pass).mov") }
    private func state(_ index: Int) -> URL { url.appendingPathComponent(name(index) + ".json") }
    private func name(_ index: Int) -> String { String(format: "%04d", index) }

    /// What a finished piece was made for. Nil if it is missing or not finished. A film is as good as ever when the search
    /// that made its state has changed since, so nothing else in there is read.
    func plan(_ index: Int) -> ProxyPlan? {
        struct Purpose: Decodable { let plan: ProxyPlan }
        return (try? Data(contentsOf: state(index))).flatMap { try? JSONDecoder().decode(Purpose.self, from: $0) }?.plan
    }

    /// Number of finished pieces that belong to the plan, and the state after the last one.
    func finished(_ plan: ProxyPlan) -> (count: Int, state: PieceState?) {
        var (count, last) = (0, PieceState?.none)
        while (last?.next ?? plan.first) < plan.end,
              let data = try? Data(contentsOf: state(count)),
              let state = try? JSONDecoder().decode(PieceState.self, from: data),
              state.plan == plan, state.next == min(plan.first + (count + 1) * Self.pieceLength, plan.end),
              (try? film(count).resourceValues(forKeys: [.fileSizeKey]).fileSize) == state.filmBytes {
            (count, last) = (count + 1, state)
        }
        return (count, last)
    }

    private static let busy = Mutex<Set<String>>([])

    /// Creates the folder and runs a pass in it when no other pass of this app is at work there. One that was cancelled
    /// still needs a moment to stop.
    func alone<Result>(_ body: () async throws -> Result) async throws -> Result {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let path = try url.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath ?? url.path
        while !Self.busy.withLock({ $0.insert(path).inserted }) { try await Task.sleep(for: .milliseconds(10)) }
        defer { Self.busy.withLock { _ = $0.remove(path) } }
        return try await body()
    }

    /// Deletes what is left of an interrupted or older pass, from this piece on.
    func clear(from index: Int) throws {
        for file in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
            let parts = file.lastPathComponent.split(separator: ".", omittingEmptySubsequences: false)
            guard let number = Int(parts[0]), name(number) == parts[0], number >= index,
                  parts.count == 2 && ["mov", "json"].contains(parts[1]) || parts.count == 3 && parts[1].hasPrefix("draft") && parts[2] == "mov" else { continue }
            try FileManager.default.removeItem(at: file)
        }
    }

    /// Makes the draft count. The state comes last: without it a film is nothing.
    func finish(_ index: Int, _ state: PieceState) throws {
        // What a crash leaves behind must not look finished, so the film is on the disk before its state.
        let file = try FileHandle(forWritingTo: draft(index))
        try file.synchronize()
        try file.close()
        try FileManager.default.moveItem(at: draft(index), to: film(index))
        var state = state
        state.filmBytes = try FileManager.default.attributesOfItem(atPath: film(index).path)[.size] as? Int ?? 0
        try JSONEncoder().encode(state).write(to: self.state(index), options: .atomic)
    }
}
