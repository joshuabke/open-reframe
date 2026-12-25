// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import ReframeCore
import SwiftUI

/// The Project on screen: its Source, the search for Cuts and the pictures of its Shots.
@MainActor @Observable
final class OpenProject {
    enum Step { case pickRange, search, shots, problem(Problem) }

    private let file: ProjectFile
    private(set) var project: Project
    private(set) var source: Source?
    private(set) var problem: Problem?
    /// The user broke off the search of a long video and may pick another part.
    private var isPickingAgain = false
    /// The search waits until the app is on screen.
    private var isPaused = false
    /// Goes up when the app comes back on screen. Work that iOS stopped in the background is done again.
    private(set) var returns = 0

    /// Frames of the Range that are searched.
    private(set) var done = 0
    /// Shots found so far. The last one may still go on.
    private(set) var found: [Range<Int>] = []
    /// Goes up when there are new pictures in `pictures`.
    private(set) var picturesVersion = 0

    private var searching: Task<Void, Never>?
    private var drawing: Task<Void, Never>?

    init(_ file: ProjectFile) {
        self.file = file
        project = file.project
        if project.state == .searchingForCuts { search() }
        if project.state == .failed { problem = Problem(searching: project.name, SourceError.readFailed(frame: 0, underlying: nil)) }
    }

    var pictures: ShotPictures { ShotPictures(folder: file.folder.thumbs) }

    var step: Step {
        if let problem { return .problem(problem) }
        if isPickingAgain { return .pickRange }
        return switch project.state {
        case .waitingForRange: .pickRange
        case .searchingForCuts, .failed: .search
        case .ready: .shots
        }
    }

    private func change(_ change: (inout Project) -> Void) {
        change(&project)
        file.save(project)
    }

    /// Opens the video for the screen that picks a part. An error says something about the video only if this was not
    /// broken off, by a search that has started or because the app came back, and if the app is active. Otherwise the
    /// screen is gone, or `returns` lets it open the video again.
    func open() async {
        do { _ = try await openSource() } catch {
            guard !Task.isCancelled, UIApplication.shared.applicationState == .active else { return }
            fail(error)
        }
    }

    private func openSource() async throws -> Source {
        if let source { return source }
        #if DEBUG
        await TestHooks.holdOpening()
        #endif
        let source = try await Source(url: file.video, rate: project.timeline.rate)
        self.source = source
        drawCover()
        return source
    }

    // MARK: Search for Cuts

    func start(_ range: Range<Int>) {
        change { $0.startSearch(in: range) }
        isPickingAgain = false
        (done, found) = (0, [])
        search()
    }

    /// After a problem.
    func tryAgain() {
        problem = nil
        // The screen that picks a part opens the video again. A search would run behind it.
        guard !isPickingAgain else { return }
        if project.state == .failed { change { $0.startSearch(in: $0.range) } }
        if project.state == .searchingForCuts { search() }
    }

    /// Whether there is still something to do here. Otherwise the Project is to be closed.
    func cancelSearch() -> Bool {
        searching?.cancel()
        isPickingAgain = project.isLong
        return isPickingAgain
    }

    /// iOS takes the decoder away in the background. So the search stops by itself. There is time to tidy up, and until
    /// the last change is on the disk.
    func pause() {
        if case .search = step {
            isPaused = true
            searching?.cancel()
        }
        let time = UIApplication.shared.beginBackgroundTask()
        Task {
            if isPaused { await searching?.value }
            do { try await file.saved() } catch { Logger.app.error("save: \(error.logText, privacy: .public)") }
            UIApplication.shared.endBackgroundTask(time)
        }
    }

    func resume() {
        returns += 1
        // Pictures cannot be made in the background either. Those that are there are not made again.
        drawCover()
        if case .shots = step { drawShots() }
        guard isPaused else { return }
        isPaused = false
        if case .search = step { search() }
    }

    /// Returns when nothing writes into the folder of the Project any more.
    func stop() async {
        searching?.cancel()
        drawing?.cancel()
        await searching?.value
        await drawing?.value
    }

    /// Goes on after the last finished piece.
    private func search() {
        // The import may have ended there. `pause` was too early then.
        if UIApplication.shared.applicationState == .background { return isPaused = true }
        let last = searching
        last?.cancel()
        searching = Task {
            await last?.value
            var interruptions = 0
            while !Task.isCancelled {
                do {
                    return try await runPass { interruptions = 0 }
                } catch {
                    if Task.isCancelled { return }
                    // Not even an unknown error says anything about the video there, and `pause` may still be on its way.
                    if UIApplication.shared.applicationState == .background { return isPaused = true }
                    Logger.app.error("search: \(error.logText, privacy: .public)")
                    interruptions += 1
                    guard error.isInterruption, interruptions <= 3 else { return fail(error) }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
    }

    private func runPass(onProgress: () -> Void) async throws {
        let source = try await openSource()
        let pass = try ProxyPass(source, range: project.range, folder: file.folder.proxy)
        // Of an interrupted pass only the finished pieces count.
        done = await lookAtFinishedPieces()?.done ?? 0
        var pieces = FoundShots.pieces(after: done)
        let result = try await reporting { show in
            try await pass.run { frames in
                show(frames)
                #if DEBUG
                TestHooks.holdSearch(after: frames)
                #endif
            }
        } to: { frames in
            done = frames
            onProgress()
            guard FoundShots.pieces(after: frames) != pieces else { return }
            pieces = FoundShots.pieces(after: frames)
            Task { await lookAtFinishedPieces() }
        }
        try Task.checkCancellation()
        change { $0.finishSearch(cuts: result.cuts) }
        drawShots()
    }

    @discardableResult private func lookAtFinishedPieces() async -> FoundShots? {
        let range = project.range
        let now = await FoundShots.read(proxy: file.folder.proxy, range: range)
        // Another part may have been picked in the meantime.
        guard let now, range == project.range else { return nil }
        found = now.shots
        draw(now.shots.dropLast())
        return now
    }

    private func fail(_ error: any Error) {
        Logger.app.error("project: \(error.logText, privacy: .public)")
        problem = Problem(searching: project.name, error)
        // A full iPhone says nothing about the video.
        if case ProxyError.diskFull = error { return }
        if project.state == .searchingForCuts { change { $0.failSearch() } }
    }

    // MARK: Pictures

    /// Makes what is missing, for example because the app was closed right after the search.
    func drawShots() { draw(project.shots.map(\.frames)) }

    private func drawCover() {
        guard let source else { return }
        draw { try? await $0.makeCover(of: source) }
    }

    private func draw(_ shots: some Sequence<Range<Int>>) {
        let (shots, proxy, range, rate) = (Array(shots), file.folder.proxy, project.range, project.timeline.rate)
        draw { try? await $0.make(for: shots, proxy: proxy, range: range, rate: rate) }
    }

    /// One after the other. A picture that cannot be made is only missing on screen.
    private func draw(_ work: @escaping @Sendable (ShotPictures) async -> Void) {
        let (last, pictures) = (drawing, pictures)
        drawing = Task {
            await last?.value
            guard !Task.isCancelled else { return }
            await work(pictures)
            picturesVersion += 1
        }
    }
}

extension Logger {
    /// Never with the user's file name: `logText` of an error leaves it out.
    static let app = Logger(subsystem: "de.joshuaboeke.OpenReframe", category: "app")
}
