// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import ReframeCore
import SwiftUI
import Synchronization

/// The Project on screen: its Source, the search for Cuts, the edits and the pictures of its Shots. It is the only place
/// that changes the Project and saves it.
///
/// The search goes on behind the overview and the editor. With every finished piece the new Shots come first, then the
/// player gets the longer film.
@MainActor @Observable
final class OpenProject {
    enum Step { case pickRange, search, shots, editor(Editing), export(Exporting), problem(Problem) }
    /// Where the editor begins.
    enum Entry { case shot(Int), start }

    private let file: ProjectFile
    private var editor: ProjectEditor
    var project: Project { editor.project }
    private(set) var source: Source?
    /// On the whole screen: nothing goes on without another try.
    private(set) var problem: Problem?
    /// The search has stopped, but what it has found can be edited.
    private(set) var searchProblem: Problem?
    /// The user broke off the search and may pick another part.
    private var isPickingAgain = false
    /// The search waits until the app is on screen.
    private var isPaused = false
    private var wasInBackground = false
    /// Goes up when the app comes back on screen. Work that iOS stopped in the background is done again.
    private(set) var returns = 0

    /// Frames of the Range that are searched, also those in the piece that is being made.
    private(set) var done = 0
    /// Frames of the finished pieces. So much of the video can be seen.
    private(set) var finished = 0
    private let brake = PassBrake()
    /// Goes up when there are new pictures in `pictures`.
    private(set) var picturesVersion = 0

    /// What is on screen once there are Shots. As long as the editor is not there yet, the screen before it.
    private var place = Place.overview
    private enum Place { case overview, editor, export }
    /// Kept while the overview is on screen, so that a tap leads there at once. An export needs its decoder and memory.
    private(set) var editing: Editing?
    /// While the overview moves the Crops. Otherwise a tap on a Shot leads into the editor.
    private(set) var moving: Moving?
    private var opening: Task<PreviewFilm, any Error>?
    private var exporting: Exporting?
    private var isStopped = false
    @ObservationIgnored private(set) lazy var autoframing = Autoframing(self)
    @ObservationIgnored private(set) lazy var looks = ShotLooks(self)
    let notice = Notice()

    private var searching: Task<Void, Never>?
    private var drawing: Task<Void, Never>?

    init(_ file: ProjectFile) {
        self.file = file
        editor = ProjectEditor(file.project)
        switch project.state {
        case .waitingForRange: break
        case .ready: finished = project.range.count
        case .searchingForCuts, .failed:
            place = .editor
            tryAgain()
        }
        watchPlayer()
    }

    var pictures: ShotPictures { ShotPictures(folder: file.folder.thumbs) }

    var step: Step {
        if let problem { return .problem(problem) }
        if isPickingAgain || project.state == .waitingForRange { return .pickRange }
        return switch (place, editing, exporting) {
        case (.editor, let editing?, _): .editor(editing)
        case (.editor, nil, _): .search
        case (.export, _, let exporting?): .export(exporting)
        default: .shots
        }
    }

    /// Not all Shots are found yet, whether the search is running or not.
    var isUnfinished: Bool { project.state != .ready }

    /// The end of this Shot is not found yet: it is the last one, and more of the video is to be searched.
    func isOpen(_ shot: Range<Int>) -> Bool { isUnfinished && shot.upperBound == project.shots.found.upperBound }

    /// Behind any screen. If only the preview could not be opened, the search goes on.
    private var isSearching: Bool {
        project.state == .searchingForCuts && searchProblem == nil && (problem == nil || problem == .preview) && !isPickingAgain
    }

    /// 0 to 1, of the whole Range.
    var shareSearched: Double { Double(done) / Double(project.range.count) }
    /// 0 to 1, of the first piece.
    var sharePrepared: Double { Double(done) / Double(min(ProxyPass.pieceLength, project.range.count)) }

    /// Something is running that the user waits for or looks at.
    var isWorking: Bool {
        switch step {
        case .search: true
        case .editor(let editing): isSearching || editing.player.isPlaying || autoframing.run != nil
        case .export(let exporting): exporting.isRunning
        case .shots: isSearching || autoframing.run != nil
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

    /// What belongs to an edit but took longer, see `ProjectEditor`. Not while a finger is down.
    func complete(_ change: (ShotList) -> ShotList) { saving { $0.complete(change) } }

    /// See `ProjectEditor`.
    /// - Returns: whether something is seen.
    func suggest(_ found: AutoframeResult, since start: ShotList, asked: Range<Int>? = nil) -> Bool {
        var isSeen = false
        saving { isSeen = $0.suggest(found, since: start, asked: asked) }
        return isSeen
    }

    /// For every movement of the fingers, see `ProjectEditor`. Saved once, at its end.
    func gesture(_ change: (ShotList) -> ShotList) { editor.gesture(change) }
    func endGesture() { saving { $0.endGesture() } }
    var isInGesture: Bool { editor.isInGesture }

    /// Finds Crops and similar Shots for the Project as it is now.
    var autoframe: Autoframe { Autoframe(project, proxy: file.folder.proxy) }

    private func saving(_ change: (inout ProjectEditor) -> Void) {
        let old = project.shots.map(\.frames)
        change(&editor)
        file.save(project)
        // Other Shots have other middle frames.
        if project.shots.map(\.frames) != old { drawShots() }
    }

    // MARK: Editor and export

    /// So that the editor is there when it is asked for. During the search it begins with the pieces that are finished.
    func prepareEditor() async {
        guard editing == nil, !isStopped, place != .export, problem == nil, !isPickingAgain, finished > 0 else { return }
        let (range, done, proxy) = (project.range, finished, file.folder.proxy)
        let opening = opening ?? Task {
            #if DEBUG
            await TestHooks.openPreviewSlowly()
            #endif
            return try await PreviewFilm(openSource(), range: range, done: done, proxy: proxy)
        }
        self.opening = opening
        defer { self.opening = nil }
        do {
            var film = try await opening.value
            while range == project.range, film.range.count < finished { film = try await film.grown(to: finished) }
            guard editing == nil, !isStopped, place != .export, !isPickingAgain, range == project.range else { return }
            editing = try Editing(self, film)
        } catch {
            Logger.app.error("preview: \(error.logText, privacy: .public)")
            // Otherwise it is tried again when the app or the overview is back.
            guard !isStopped, place != .export, UIApplication.shared.applicationState == .active else { return }
            problem = .preview
        }
    }

    func openEditor(at entry: Entry) async {
        // Its index may be another one by the time the editor is there.
        let start = if case .shot(let index) = entry, project.shots.indices.contains(index) { project.shots[index].start } else { project.range.lowerBound }
        await prepareEditor()
        guard let editing, place == .overview else { return }
        autoframing.goOn()
        switch entry {
        case .shot: editing.select(project.shots.index(at: start) ?? 0)
        case .start:
            editing.select(0)
            editing.play()
        }
        stopMoving()
        place = .editor
    }

    /// In the overview. Begins with the Shot that was looked at last.
    func startMoving() {
        autoframing.goOn()
        moving = Moving(self, at: editing?.shot.start ?? project.range.lowerBound)
    }

    func stopMoving() {
        moving?.dropDragging()
        moving = nil
    }

    func showOverview() {
        editing?.dropDragging()
        endGesture()
        editing?.pause()
        autoframing.stopMovementSearch()
        stopMoving()
        (place, exporting) = (.overview, nil)
    }

    /// The export makes its film from the Shots as they are now, so Autoframe does not change them any more.
    func openExport() {
        guard !isUnfinished else { return notice.say("Exportieren geht, sobald alle Schnitte gefunden sind.") }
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
        // Everything that was made for another part.
        closeEditor()
        drawing?.cancel()
        (opening, done, finished, place) = (nil, 0, 0, .editor)
        change { $0.startSearch(in: range) }
        isPickingAgain = false
        drawCover()
        search()
    }

    /// After a problem, on the whole screen or only of the search.
    func tryAgain() {
        // Pieces of the Proxy that are missing are made again. The Shots stay as they are.
        if problem == .preview {
            autoframing.interrupt()
            (done, finished, place) = (0, 0, .editor)
            change { $0.failSearch() }
        }
        (problem, searchProblem) = (nil, nil)
        if project.state == .failed { change { $0.startSearch(in: $0.range) } }
        // The screen that picks a part opens the video again by itself. A search would run behind it unseen.
        if project.state == .searchingForCuts, !isPickingAgain { search() }
    }

    /// Back to the screen that picks a part.
    func cancelSearch() {
        searching?.cancel()
        isPickingAgain = true
    }

    /// iOS takes the decoder away in the background. So the search stops by itself. There is time to tidy up, and until
    /// the last change is on the disk.
    func pause() {
        wasInBackground = true
        if isSearching {
            isPaused = true
            searching?.cancel()
        }
        moving?.dropDragging()
        endGesture()
        editing?.pause()
        exporting?.interrupt()
        autoframing.interrupt(isLeaving: true)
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
        drawShots()
        // Not after a look at the control centre: there the video goes on.
        if wasInBackground { editing?.player.reload() }
        autoframing.returned()
        wasInBackground = false
        guard isPaused else { return }
        isPaused = false
        if isSearching { search() }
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
        // The Project may have been opened there. `pause` was too early then.
        if UIApplication.shared.applicationState == .background { return isPaused = true }
        let last = searching
        last?.cancel()
        searching = Task {
            await last?.value
            // A new try begins with what the one before had finished. Only a frame that none has reached is progress.
            var (interruptions, furthest) = (0, 0)
            while !Task.isCancelled {
                do {
                    return try await runPass { frames in
                        if frames > furthest { (interruptions, furthest) = (0, frames) }
                    }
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

    private func runPass(onProgress: (Int) -> Void) async throws {
        let source = try await openSource()
        let pass = try ProxyPass(source, range: project.range, folder: file.folder.proxy)
        let (found, brake) = (LastFound(), brake)
        let result = try await reporting { show in
            try await pass.run(brake: brake) { frames in
                show((frames, found.value))
                #if DEBUG
                TestHooks.holdSearch(after: frames)
                #endif
            } found: { news in
                found.value = news
                show((news.done, news))
            }
        } to: { (frames, found) in
            done = frames
            if let found { try await take(found) }
            #if DEBUG
            try TestHooks.breakSearch(after: frames)
            #endif
            onProgress(frames)
        }
        try Task.checkCancellation()
        saving { $0.finishSearch(cuts: result.cuts) }
        editing?.shotsChanged()
        // The last Shot has its end now, so its picture is another one.
        drawShots()
    }

    /// Steps of the pass may be left out on their way to the screen. So every one brings what was found last.
    private final class LastFound: Sendable {
        private let found = Mutex<FoundShots?>(nil)
        var value: FoundShots? {
            get { found.withLock(\.self) }
            set { found.withLock { $0 = newValue } }
        }
    }

    /// The same may come many times.
    private func take(_ found: FoundShots) async throws {
        try Task.checkCancellation()
        if found.done > finished {
            finished = found.done
            saving { $0.add(found) }
            editing?.shotsChanged()
        }
        guard let editing else {
            if opening == nil { Task { await prepareEditor() } }
            return
        }
        while self.editing === editing, editing.player.film.range.count < finished {
            let film = try await editing.player.film.grown(to: finished)
            guard self.editing === editing else { return }
            editing.grow(to: film)
        }
    }

    /// Whatever is on screen: the search gives way to the player if it has to, but not to one that waits for the search. And
    /// a player does not wait for a search that has stopped.
    private func watchPlayer() {
        let (isWaiting, isBusy, hasStopped) = withObservationTracking {
            (editing?.player.isWaiting ?? false, editing?.needsDecoder ?? false, searchProblem != nil)
        } onChange: { [weak self] in
            Task { @MainActor in self?.watchPlayer() }
        }
        brake.isOn = SearchPriority.playerNeedsBrake && isBusy && !isWaiting
        if isWaiting, hasStopped { editing?.pause() }
    }

    private func fail(_ error: any Error) {
        Logger.app.error("project: \(error.logText, privacy: .public)")
        let problem = Problem(searching: project.name, error)
        // With a finished piece there is something to go on with.
        if finished > 0, !isPickingAgain {
            searchProblem = problem
            AccessibilityNotification.Announcement(problem.title).post()
        } else {
            self.problem = problem
        }
        // A full iPhone says nothing about the video.
        if case ProxyError.diskFull = error { return }
        if project.state == .searchingForCuts { change { $0.failSearch() } }
    }

    // MARK: Pictures

    /// The frames a Shot has its picture from: all of them. The middle of a Shot whose end is not found yet would be
    /// another one with every piece, so there it is the first ten seconds or so.
    func framesOfPicture(_ shot: Range<Int>) -> Range<Int> {
        isOpen(shot) ? shot.prefix(ProxyPass.pieceLength) : shot
    }

    /// Makes what is missing, for example because the app was closed right after the search.
    func drawShots() {
        guard finished > 0, !project.shots.found.isEmpty else { return }
        draw(project.shots.map { framesOfPicture($0.frames) })
    }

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
