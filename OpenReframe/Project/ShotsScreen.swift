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
                    if project.isUnfinished { SearchWords(project: project) } else { OverviewWords(project: project) }
                    LazyVGrid(columns: Array(repeating: GridItem(spacing: 10, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 14) {
                        ForEach(visible(shots), id: \.element.id) { index, shot in
                            Button { open(.shot(index)) } label: {
                                ShotTile(project: project, shot: shot, number: index + 1)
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

    /// Only those with a "?", as long as there are some and the user wants to see them.
    private func visible(_ shots: ShotList) -> [(offset: Int, element: Shot)] {
        let all = Array(shots.enumerated())
        guard project.autoframing.showsOnlyUnsure, !project.isUnfinished, shots.contains(where: \.isUnsure) else { return all }
        return all.filter(\.element.isUnsure)
    }

    /// The panel of a run never moves the card that started it: a second tap must not land on "Abbrechen".
    private var actions: some View {
        let (run, waits) = (project.autoframing.run, project.autoframing.waits(for: .all))
        return VStack(spacing: 8) {
            if let run, !typeSize.isAccessibilitySize { RunPanel(project: project, run: run) }
            let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                card(.iconMove, "Alle verschieben", "Ein Ausschnitt fürs ganze Video") { open(.all) }
                card(.iconAutoframe, "Autoframe", waits ? "Wenn alle Schnitte gefunden sind" : "Setzt ihn für dich auf die Personen", isWaiting: waits) {
                    project.autoframing.start(.all)
                }
                // One that waits says why.
                .disabled(run != nil && !waits)
                .opacity(run == nil || waits ? 1 : 0.4)
            }
            .fixedSize(horizontal: false, vertical: true)
            if let run, typeSize.isAccessibilitySize { RunPanel(project: project, run: run) }
            Button { open(.start) } label: {
                Icon(.iconPlay)
                Text("Von vorn ansehen")
            }
            .buttonStyle(.wide(.plain))
        }
    }

    /// - Parameter isWaiting: it looks like a `Pill` that waits.
    private func card(_ icon: ImageResource, _ title: LocalizedStringKey, _ detail: LocalizedStringKey, isWaiting: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon(icon).opacity(isWaiting ? 0.75 : 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).lettering(.actionTitle).lineLimit(typeSize >= .xxLarge ? nil : 1).minimumScaleFactor(0.8).opacity(isWaiting ? 0.75 : 1)
                    Text(detail).lettering(.actionDetail).foregroundStyle(.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(isWaiting ? .muted : .text)
            .padding(EdgeInsets(top: 11, leading: 12, bottom: 11, trailing: 8))
            .frame(minHeight: 70, maxHeight: .infinity)
            .background(.panel, in: .rect(cornerRadius: Look.radius))
        }
        .buttonStyle(.tap)
    }

    private func open(_ entry: OpenProject.Entry) { Task { await project.openEditor(at: entry) } }
}
