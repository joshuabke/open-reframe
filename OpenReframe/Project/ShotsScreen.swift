// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The overview: all Shots, or those that are found so far, and what can be done with all of them.
struct ShotsScreen: View {
    let project: OpenProject
    let close: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shots = project.project.shots
        VStack(spacing: 0) {
            Header(icon: .iconLeft, name: "Zurück", back: close) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(shots.count == 1 ? "1 Shot" : "\(shots.count) Shots").lettering(.header)
                    Text(project.isUnfinished ? "bisher" : "in \(project.project.targetRatio.description)").lettering(.headerDetail).foregroundStyle(.muted)
                }
            } buttons: {
                HeaderButton(icon: .iconUndo, name: "Rückgängig", action: project.undo).disabled(!project.canUndo)
                Pill(name: "Export", isMain: true, isWaiting: project.isUnfinished, action: project.openExport)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if project.isUnfinished {
                        SearchWords(project: project)
                    } else {
                        Text(
                            shots.contains(where: \.isChangedByHand) || !shots.allSatisfy { $0.framing == .centred }
                                ? "Tippe auf einen Shot, wenn der Ausschnitt dort woanders hin soll."
                                : "Der Ausschnitt sitzt überall in der Mitte. Tippe auf einen Shot, wenn er dort woanders hin soll."
                        )
                        .lettering(.body)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(spacing: 10, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 14) {
                        ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                            Button { open(.shot(index)) } label: {
                                ShotTile(
                                    project: project, frames: shot.frames, framing: shot.framing, number: index + 1, showsLength: true,
                                    isChangedByHand: shot.isChangedByHand
                                )
                            }
                            .buttonStyle(.tap)
                        }
                        if project.isUnfinished { searchTile }
                    }
                    if typeSize.isAccessibilitySize { actions }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .overlay(alignment: .bottom) { if let notice = project.notice.text { NoticeLabel(text: notice).padding(.bottom, 10) } }
            if !typeSize.isAccessibilitySize {
                actions
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .overlay(alignment: .top) { Color.line.frame(height: 1) }
            }
        }
        .foregroundStyle(.text)
        .background(.ground)
        .accessibilityAction(.escape, close)
        .onAppear { project.drawShots() }
        .task(id: project.returns) { await project.prepareEditor() }
    }

    private var searchTile: some View {
        VStack(alignment: .leading, spacing: 5) {
            SearchTile(project: project, ring: 34).aspectRatio(project.project.targetRatio.value, contentMode: .fit)
            if project.searchProblem == nil { Text("sucht").lettering(.shotLength).foregroundStyle(.muted).accessibilityHidden(true) }
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Button { open(.all) } label: {
                HStack(spacing: 8) {
                    Icon(.iconMove)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Alle verschieben").lettering(.actionTitle)
                        Text("Ein Ausschnitt fürs ganze Video").lettering(.actionDetail).foregroundStyle(.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(EdgeInsets(top: 11, leading: 12, bottom: 11, trailing: 8))
                .frame(minHeight: 70)
                .background(.panel, in: .rect(cornerRadius: Look.radius))
            }
            .buttonStyle(.tap)
            Button { open(.start) } label: {
                Icon(.iconPlay)
                Text("Von vorn ansehen")
            }
            .buttonStyle(.wide(.plain))
        }
    }

    private func open(_ entry: OpenProject.Entry) { Task { await project.openEditor(at: entry) } }
}
