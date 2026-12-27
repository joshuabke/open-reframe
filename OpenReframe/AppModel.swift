// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import ReframeCore
import SwiftUI

/// What is on screen, and the way from one screen to the next.
@MainActor @Observable
final class AppModel {
    enum Screen {
        case tutorial
        case library
        case importing(Importing)
        case importProblem(Problem, Importing)
        case project(OpenProject)
    }

    private(set) var screen = Screen.library
    /// Nil until they are read.
    private(set) var entries: [Library.Entry]?
    var targetRatio = TargetRatio.portrait

    private let library: Library
    private var importWork: Task<Void, Never>?
    private var isOpening = false
    /// The Project closed last, until nothing writes into its folder any more.
    private var closing: Task<Void, Never>?

    init(library: Library) { self.library = library }

    func load() async {
        do {
            let entries = try await library.entries()
            self.entries = entries
            showTutorialOnce(hasVideos: !entries.isEmpty)
        } catch {
            Logger.app.error("library: \(error.logText, privacy: .public)")
            entries = entries ?? []
        }
    }

    /// Something is running that the user waits for, so the iPhone must not lock itself.
    var isWorking: Bool {
        switch screen {
        case .importing: return true
        case .project(let project): return project.isWorking
        case .tutorial, .library, .importProblem: return false
        }
    }

    // MARK: Tutorial

    /// Before the first video. Who has some knows the app already.
    private func showTutorialOnce(hasVideos: Bool) {
        #if DEBUG
        guard TestHooks.showsTutorial else { return }
        #endif
        guard !Settings.hasSeenTutorial, case .library = screen else { return }
        if hasVideos { Settings.hasSeenTutorial = true } else { screen = .tutorial }
    }

    func showTutorial() { screen = .tutorial }

    /// At its end, or skipped.
    func endTutorial() {
        Settings.hasSeenTutorial = true
        screen = .library
    }

    // MARK: Import

    /// Also for another try with what is already loaded.
    func start(_ importing: Importing) {
        screen = .importing(importing)
        importWork = Task {
            do {
                let file = try await importing.run(into: library, targetRatio: targetRatio)
                importing.discard()
                #if DEBUG
                await TestHooks.stayInBackground(during: "imported")
                #endif
                // Cancelled in the last moment, when it was already in the Library.
                if Task.isCancelled {
                    try await library.delete(file.id)
                    return await load()
                }
                screen = .project(OpenProject(file))
            } catch {
                if Task.isCancelled { return importing.discard() }
                Logger.app.error("import: \(error.logText, privacy: .public)")
                screen = .importProblem(Problem(loading: importing.name, error), importing)
            }
        }
    }

    func cancelImport() {
        importWork?.cancel()
        showLibrary()
    }

    // MARK: Projects

    /// Only one at a time, and only if the user still waits for it: a second tap would start another search in the
    /// same folder, which nobody sees and nobody can cancel.
    func open(_ entry: Library.Entry) async {
        guard !isOpening else { return }
        isOpening = true
        defer { isOpening = false }
        // Otherwise the search of the one closed last may still save, over what is changed here.
        await closing?.value
        do {
            let file = try await library.open(entry.id)
            #if DEBUG
            await TestHooks.stayInBackground(during: "opening")
            #endif
            guard case .library = screen, entries?.contains(where: { $0.id == entry.id }) == true else { return }
            screen = .project(OpenProject(file))
        } catch {
            Logger.app.error("open: \(error.logText, privacy: .public)")
            await load()
        }
    }

    func delete(_ entry: Library.Entry) async {
        entries?.removeAll { $0.id == entry.id }
        await closing?.value
        do { try await library.delete(entry.id) } catch { Logger.app.error("delete: \(error.logText, privacy: .public)") }
        await load()
    }

    func showLibrary() {
        if case .importProblem(_, let importing) = screen { importing.discard() }
        if case .project(let project) = screen {
            let last = closing
            closing = Task {
                await last?.value
                await project.stop()
            }
        }
        screen = .library
        Task {
            await load()
            // Sizes and pictures as they are when nothing is written any more.
            guard let closing else { return }
            await closing.value
            await load()
        }
    }

    // MARK: Foreground and background

    func changed(to phase: ScenePhase) {
        switch (screen, phase) {
        case (.importing(let importing), .background): importing.enteredBackground()
        case (.project(let project), .background): project.pause()
        case (.project(let project), .active): project.resume()
        default: break
        }
    }
}
