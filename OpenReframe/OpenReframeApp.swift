// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import PhotosUI
import ReframeCore
import SwiftUI

@main
struct OpenReframeApp: App {
    @State private var model: AppModel

    init() {
        var folder = Library.standardFolder
        #if DEBUG
        folder = TestHooks.library ?? folder
        #endif
        _model = State(initialValue: AppModel(library: Library(folder: folder)))
        Task.detached(priority: .utility) { Inbox.clear() }
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            RootView(model: model).frame(width: TestHooks.size?.width, height: TestHooks.size?.height).preferredColorScheme(TestHooks.look)
            #else
            RootView(model: model)
            #endif
        }
    }
}

struct RootView: View {
    @Bindable var model: AppModel
    @Environment(\.scenePhase) private var phase
    @State private var isPickingPhoto = false
    @State private var isPickingFile = false
    @State private var photo: PhotosPickerItem?

    var body: some View {
        content
            .background(.ground)
            .tint(.strong)
            .task { await model.load() }
            .onChange(of: phase) { model.changed(to: phase) }
            .onChange(of: model.isWorking) { UIApplication.shared.isIdleTimerDisabled = model.isWorking }
            // Runs outside of the app, so it needs no permission. `current`: the file as it is stored.
            .photosPicker(isPresented: $isPickingPhoto, selection: $photo, matching: .videos, preferredItemEncoding: .current)
            .onChange(of: photo) {
                guard let photo else { return }
                self.photo = nil
                model.start(Importing(.photos(photo)))
            }
            .fileImporter(isPresented: $isPickingFile, allowedContentTypes: [.movie]) { result in
                if case .success(let url) = result { model.start(Importing(.file(url))) }
            }
    }

    @ViewBuilder private var content: some View {
        switch model.screen {
        case .tutorial:
            TutorialScreen(close: model.endTutorial)
        case .library:
            LibraryScreen(model: model, pickPhoto: pickPhoto, pickFile: pickFile, openTutorial: model.showTutorial)
        case .importing(let importing):
            LoadingScreen(importing: importing, cancel: model.cancelImport)
        case .importProblem(let problem, let importing):
            ProblemScreen(problem: problem) {
                switch problem.remedy {
                case .again:
                    Button("Noch einmal versuchen") { model.start(importing) }.buttonStyle(.wide(.main))
                    Button("Zurück") { model.showLibrary() }.buttonStyle(.wide(.quiet))
                case .otherVideo:
                    Button {
                        model.showLibrary()
                        if case .photos = importing.pick { pickPhoto() } else { pickFile() }
                    } label: {
                        Icon(.iconVideo)
                        Text("Anderes Video auswählen")
                    }
                    .buttonStyle(.wide(.main))
                }
            }
        case .project(let project):
            ProjectScreen(project: project, close: model.showLibrary)
        }
    }

    private func pickPhoto() { isPickingPhoto = true }

    private func pickFile() {
        #if DEBUG
        if let file = TestHooks.file { return model.start(Importing(.file(file))) }
        #endif
        isPickingFile = true
    }
}

struct ProjectScreen: View {
    let project: OpenProject
    let close: () -> Void

    var body: some View {
        switch project.step {
        case .pickRange: RangeScreen(project: project, close: close)
        case .search: SearchScreen(project: project, cancel: project.cancelSearch)
        case .shots: ShotsScreen(project: project, close: close)
        case .editor(let editing): EditorScreen(project: project, editing: editing)
        case .export(let exporting): ExportScreen(project: project, exporting: exporting)
        case .problem(let problem):
            ProblemScreen(problem: problem) {
                Button("Noch einmal versuchen", action: project.tryAgain).buttonStyle(.wide(.main))
                Button("Deine Videos", action: close).buttonStyle(.wide(.quiet))
            }
        }
    }
}
