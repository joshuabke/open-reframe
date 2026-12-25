// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import ReframeCore
import SwiftUI

/// The Project on screen: its Source, the search for Cuts, the edits and the pictures of its Shots. It is the only place
/// that changes the Project and saves it.
@MainActor @Observable
final class OpenProject {
    enum Step { case pickRange, search, shots, editor(Editing), export(Exporting), problem(Problem) }
    /// Where the editor begins.
    enum Entry { case shot(Int), all, start }

    private let file: ProjectFile
    private var editor: ProjectEditor
    var project: Project { editor.project }
    private(set) var source: Source?
    private(set) var problem: Problem?
    /// The user broke off the search of a long video and may pick another part.
    private var isPickingAgain = false
    /// The search waits until the app is on screen.
    private var isPaused = false
    private var wasInBackground = false
    /// Goes up when the app comes back on screen. Work that iOS stopped in the background is done again.
    private(set) var returns = 0

    /// Frames of the Range that are searched.
    private(set) var done = 0
    /// Shots found so far. The last one may still go on.
    private(set) var found: [Range<Int>] = []
    /// Goes up when there are new pictures in `pictures`.
    private(set) var picturesVersion = 0

    /// What is on screen once there are Shots.
    private var place = Place.overview
    private enum Place { case overview, editor, export }
    /// Kept while the overview is on screen, so that a tap leads there at once. An export needs its decoder and memory.
    private(set) var editing: Editing?
    private var opening: Task<PreviewFilm, any Error>?
    private var exporting: Exporting?
    private var isStopped = false
    @ObservationIgnored private(set) lazy var autoframing = Autoframing(self)
    @ObservationIgnored private(set) lazy var looks = ShotLooks(self)

    private var searching: Task<Void, Never>?
    private var drawing: Task<Void, Never>?

    init(_ file: ProjectFile) {
        self.file = file
        editor = ProjectEditor(file.project)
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
        case .ready:
            switch (place, editing, exporting) {
            case (.editor, let editing?, _): .editor(editing)
            case (.export, _, let exporting?): .export(exporting)
            default: .shots
            }
        }
    }

    /// Something is running that the user waits for or looks at.
    var isWorking: Bool {
        switch step {
        case .search: true
        case .editor(let editing): editing.player.isPlaying || autoframing.run != nil
        case .export(let exporting): exporting.isRunning
        case .shots: autoframing.run != nil
        case .pickRange, .problem: false
        }
    }

    private func change(_ change: (inout Project) -> Void) { saving { $0.update(change) } }

    // MARK: Edits

    var canUndo: Bool { editor.canUndo }
    var canRedo: Bool { editor.canRedo }

    func edit(_ change: (ShotList) -> ShotList) { saving { $0.edit(change) } }
    func undo() {
        saving { $0.undo() }
        autoframing.wasUndone()
    }

    func redo() { saving { $0.redo() } }

    /// For every movement of the fingers, see `ProjectEditor`. Saved once, at its end.
    func gesture(_ change: (ShotList) -> ShotList) { editor.gesture(change) }
    func endGesture() { saving { $0.endGesture() } }
    var isInGesture: Bool { editor.isInGesture }

    /// Finds Crops and similar Shots for the Project as it is now.
    var autoframe: Autoframe { Autoframe(project, proxy: file.folder.proxy) }

    /// On top of the picture in the editor, and to VoiceOver on every screen.
    func say(_ text: String) {
        if place == .editor, let editing { editing.say(text) } else { AccessibilityNotification.Announcement(text).post() }
    }

    private func saving(_ change: (inout ProjectEditor) -> Void) {
        let old = project.shots.map(\.frames)
        change(&editor)
        file.save(project)
        // Other Shots have other middle frames.
        if case .ready = project.state, project.shots.map(\.frames) != old { drawShots() }
    }

    // MARK: Editor and export

    /// So that the editor is there when it is asked for.
    func prepareEditor() async {
        guard editing == nil, !isStopped, place != .export, case .ready = project.state else { return }
        let (range, proxy) = (project.range, file.folder.proxy)
        let opening = opening ?? Task {
            #if DEBUG
            await TestHooks.openPreviewSlowly()
            #endif
            return try await PreviewFilm(openSource(), range: range, proxy: proxy)
        }
        self.opening = opening
        defer { self.opening = nil }
        do {
            let film = try await opening.value
            guard editing == nil, !isStopped, place != .export, film.range == project.range else { return }
            editing = try Editing(self, film)
        } catch {
            Logger.app.error("preview: \(error.logText, privacy: .public)")
            // Otherwise it is tried again when the app or the overview is back.
            guard !isStopped, place != .export, UIApplication.shared.applicationState == .active else { return }
            problem = .preview
        }
    }

    func openEditor(at entry: Entry) async {
        await prepareEditor()
        guard let editing, place == .overview else { return }
        autoframing.goOn()
        switch entry {
        case .shot(let index): editing.select(index)
        case .all: editing.selectAll()
        case .start:
            editing.select(0)
            editing.play()
        }
        place = .editor
    }

    func showOverview() {
        editing?.dropDragging()
        endGesture()
        editing?.pause()
        (place, exporting) = (.overview, nil)
    }

    /// The export makes its film from the Shots as they are now, so Autoframe does not change them any more.
    func openExport() {
        editing?.dropDragging()
        endGesture()
        autoframing.interrupt()
        closeEditor()
        exporting = Exporting(self, to: file.folder.export)
        place = .export
    }

    private func closeEditor() {
        editing?.close()
        editing = nil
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

    func openSource() async throws -> Source {
        if let source { return source }
        #if DEBUG
        await TestHooks.holdOpening()
        #endif
        var attempt = 0
        while true {
            attempt += 1
            do {
                #if DEBUG
                try TestHooks.takeDecoderAway(during: "reopening", times: 2)
                #endif
                let source = try await Source(url: file.video, rate: project.timeline.rate)
                self.source = source
                drawCover()
                return source
            } catch {
                Logger.app.error("open video: \(error.logText, privacy: .public)")
                // iOS may take the decoder away for a moment on screen too. That says nothing about the video.
                guard error.isInterruption, attempt <= 3, !Task.isCancelled, UIApplication.shared.applicationState == .active else { throw error }
                try await Task.sleep(for: .seconds(1))
            }
        }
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
        // Pieces of the Proxy that are missing are made again. The Shots stay as they are.
        if problem == .preview {
            autoframing.interrupt()
            change { $0.failSearch() }
        }
        problem = nil
        if project.state == .failed { change { $0.startSearch(in: $0.range) } }
        // The screen that picks a part opens the video again by itself. A search would run behind it unseen.
        if project.state == .searchingForCuts, !isPickingAgain { search() }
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
        wasInBackground = true
        if case .search = step {
            isPaused = true
            searching?.cancel()
        }
        endGesture()
        editing?.pause()
        exporting?.interrupt()
        autoframing.interrupt()
        #if DEBUG
        TestHooks.holdNothingMore()
        #endif
        let time = UIApplication.shared.beginBackgroundTask()
        Task {
            if isPaused { await searching?.value }
            await exporting?.ended()
            await autoframing.ended()
            do { try await file.saved() } catch { Logger.app.error("save: \(error.logText, privacy: .public)") }
            UIApplication.shared.endBackgroundTask(time)
        }
    }

    func resume() {
        returns += 1
        // Pictures cannot be made in the background either. Those that are there are not made again.
        drawCover()
        if case .ready = project.state { drawShots() }
        // Not after a look at the control centre: there the video goes on.
        if wasInBackground {
            editing?.player.reload()
            autoframing.returned()
        }
        wasInBackground = false
        guard isPaused else { return }
        isPaused = false
        if case .search = step { search() }
    }

    /// Returns when nothing writes into the folder of the Project any more.
    func stop() async {
        isStopped = true
        endGesture()
        closeEditor()
        exporting?.cancel()
        autoframing.cancel()
        searching?.cancel()
        drawing?.cancel()
        await exporting?.ended()
        await autoframing.ended()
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
