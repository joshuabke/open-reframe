// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import ReframeCore
import SwiftUI

/// What is on screen, and the way from one screen to the next.
@MainActor @Observable
final class AppModel {
    enum Screen {
        case library
        case importing(Importing)
        case importProblem(Problem, Pick)
        case project(OpenProject)
    }

    private(set) var screen = Screen.library
    /// Nil until they are read.
    private(set) var entries: [Library.Entry]?
    var targetRatio = TargetRatio.portrait

    private let library: Library
    private var importWork: Task<Void, Never>?
    /// The Project closed last, until nothing writes into its folder any more.
    private var closing: Task<Void, Never>?

    init(library: Library) { self.library = library }

    func load() async {
        do { entries = try await library.entries() } catch {
            Logger.app.error("library: \(error.logText, privacy: .public)")
            entries = entries ?? []
        }
    }

    /// Something is running that the user waits for, so the iPhone must not lock itself.
    var isWorking: Bool {
        switch screen {
        case .importing: return true
        case .project(let project): if case .search = project.step { return true } else { return false }
        case .library, .importProblem: return false
        }
    }

    // MARK: Import

    func start(_ pick: Pick) {
        let importing = Importing(pick)
        screen = .importing(importing)
        importWork = Task {
            do {
                let file = try await importing.run(into: library, targetRatio: targetRatio)
                // Cancelled in the last moment, when it was already in the Library.
                if Task.isCancelled {
                    try await library.delete(file.id)
                    return await load()
                }
                screen = .project(OpenProject(file))
            } catch {
                if Task.isCancelled { return }
                Logger.app.error("import: \(error.logText, privacy: .public)")
                screen = .importProblem(Problem(loading: importing.name, error), pick)
            }
        }
    }

    func cancelImport() {
        importWork?.cancel()
        showLibrary()
    }

    // MARK: Projects

    func open(_ entry: Library.Entry) async {
        do {
            screen = .project(OpenProject(try await library.open(entry.id)))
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
        guard case .project(let project) = screen else { return }
        switch phase {
        case .background: project.pause()
        case .active: project.resume()
        default: break
        }
    }
}
