// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The overview: all Shots, or those that are found so far, and what can be done with all of them. While it moves the
/// Crops, the same pictures stay on screen.
struct ShotsScreen: View {
    let project: OpenProject
    let close: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Of the part of the list that is seen.
    @State private var space = CGSize.zero

    var body: some View {
        let moving = project.moving
        VStack(spacing: 0) {
            if let moving { MovingHeader(project: project, moving: moving) } else { header }
            ScrollViewReader { list in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if moving == nil { if project.isUnfinished { SearchWords(project: project) } else { OverviewWords(project: project) } }
                        tiles(moving)
                        if typeSize.isAccessibilitySize, moving == nil { actions }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, moving == nil ? 6 : 8)
                    // Fingers can move all Shots everywhere, also below a few pictures.
                    .frame(minHeight: space.height, alignment: .top)
                    .overlay { if let moving, moving.kind == .all { FingersView(moving: moving, isOnList: true) } }
                    .coordinateSpace(.named(Self.list))
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
                // Also when the panel with the picture comes and takes some of the room.
                .onChange(of: moving?.kind == .one ? [CGFloat(moving?.picked ?? 0), space.height] : nil) { _, place in
                    guard place != nil, let moving else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { list.scrollTo(project.project.shots[moving.picked].id) }
                }
            }
            .overlay(alignment: .bottom) { if let notice = project.notice.text { NoticeLabel(notice: project.notice, text: notice).padding(.bottom, 10) } }
            if let moving {
                if let run = project.autoframing.run {
                    RunPanel(project: project, run: run).padding(.horizontal, 16).padding(.vertical, 8).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                }
                MovingPanel(project: project, moving: moving, width: space.width)
            } else if !typeSize.isAccessibilitySize {
                actions
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .overlay(alignment: .top) { Color.line.frame(height: 1) }
            }
        }
        .foregroundStyle(.text)
        .background(.ground)
        .accessibilityAction(.escape, moving == nil ? close : project.stopMoving)
        .onAppear { project.drawShots() }
        .task(id: project.returns) { await project.prepareEditor() }
    }

    private var header: some View {
        let shots = project.project.shots
        return Header(icon: .iconLeft, name: "Zurück", back: close) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(shots.count == 1 ? "1 Shot" : "\(shots.count) Shots").lettering(.header)
                Text(project.isUnfinished ? "bisher" : "in \(project.project.targetRatio.description)").lettering(.headerDetail).foregroundStyle(.muted)
            }
        } buttons: {
            HeaderButton(icon: .iconUndo, name: "Rückgängig", action: project.undo).disabled(!project.canUndo)
            Pill(name: "Export", isMain: true, isWaiting: project.isUnfinished, action: project.openExport)
        }
    }

    // MARK: The Shots

    nonisolated private static let list = "shots"

    private func tiles(_ moving: Moving?) -> some View {
        let (areAllMoving, picked) = (moving?.kind == .all, moving?.kind == .one ? moving?.picked : nil)
        let ratio = project.project.targetRatio.value
        return LazyVGrid(columns: Array(repeating: GridItem(spacing: 10, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 14) {
            ForEach(visible(project.project.shots), id: \.element.id) { index, shot in
                Button { if let moving { moving.pick(index) } else { open(.shot(index)) } } label: {
                    ShotTile(project: project, shot: shot, number: index + 1, isPicked: index == picked, stays: areAllMoving && shot.isChangedByHand)
                }
                .buttonStyle(.tap)
                .accessibilityRemoveTraits(areAllMoving ? .isButton : [])
                .accessibilityAddTraits(index == picked ? .isSelected : [])
                .onGeometryChange(for: CGRect?.self) { moving == nil ? nil : $0.frame(in: .named(Self.list)) } action: { tile in
                    // The picture is at the top of its tile and as wide.
                    if let tile { moving?.places.set(CGRect(x: tile.minX, y: tile.minY, width: tile.width, height: tile.width / ratio), of: shot.start) }
                }
            }
            if project.isUnfinished {
                searchTile
                    .onGeometryChange(for: CGRect?.self) { moving == nil ? nil : $0.frame(in: .named(Self.list)) } action: { moving?.places.setSearch($0) }
            }
        }
    }

    private var searchTile: some View {
        VStack(alignment: .leading, spacing: 5) {
            SearchTile(project: project, ring: 34).aspectRatio(project.project.targetRatio.value, contentMode: .fit)
            if project.searchProblem == nil { Text("sucht").lettering(.shotLength).foregroundStyle(.muted).accessibilityHidden(true) }
        }
    }

    /// Only those with a "?", as long as there are some and the user wants to see them. All of them while they move.
    private func visible(_ shots: ShotList) -> [(offset: Int, element: Shot)] {
        let all = Array(shots.enumerated())
        guard project.moving == nil, project.autoframing.showsOnlyUnsure, !project.isUnfinished, shots.contains(where: \.isUnsure) else { return all }
        return all.filter(\.element.isUnsure)
    }

    /// The panel of a run never moves the card that started it: a second tap must not land on "Abbrechen".
    private var actions: some View {
        let (run, waits) = (project.autoframing.run, project.autoframing.waits(for: .all))
        return VStack(spacing: 8) {
            if let run, !typeSize.isAccessibilitySize { RunPanel(project: project, run: run) }
            let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                card(.iconMove, "Verschieben", "Alle zusammen oder einzeln", action: project.startMoving)
                    .background(.panel, in: .rect(cornerRadius: Look.radius))
                HStack(spacing: 0) {
                    card(.iconAutoframe, "Autoframe", waits ? "Wenn alle Schnitte gefunden sind" : "Setzt ihn für dich in allen Shots", isWaiting: waits) {
                        project.autoframing.start(.all)
                    }
                    Color.line.frame(width: 1).padding(.vertical, 13)
                    AttentionForAllButton(autoframing: project.autoframing)
                }
                .background(.panel, in: .rect(cornerRadius: Look.radius))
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

    /// - Parameter detail: only for VoiceOver.
    /// - Parameter isWaiting: it looks like a `Pill` that waits.
    private func card(_ icon: ImageResource, _ title: LocalizedStringKey, _ detail: LocalizedStringKey, isWaiting: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Icon(icon)
                Text(title).lettering(.actionTitle).lineLimit(typeSize >= .xxLarge ? nil : 1).minimumScaleFactor(0.8)
            }
            .opacity(isWaiting ? 0.75 : 1)
            .foregroundStyle(isWaiting ? .muted : .text)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity)
        }
        .buttonStyle(.tap)
        .accessibilityLabel(Text("\(Text(title)), \(Text(detail))"))
    }

    private func open(_ entry: OpenProject.Entry) { Task { await project.openEditor(at: entry) } }
}
