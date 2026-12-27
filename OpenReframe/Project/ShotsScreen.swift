// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import ReframeCore
import SwiftUI

/// The overview: all Shots, or those that are found so far, and what can be done with all of them or with the picked ones.
/// While it moves the Crops, the same pictures stay on screen. What is picked is in `Overview`.
struct ShotsScreen: View {
    let project: OpenProject
    let close: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Of the part of the list that is seen.
    @State private var space = CGSize.zero
    /// Of what lies on the end of the list.
    @State private var topHeight: CGFloat = 0
    /// The looks cannot be read. That does not keep anybody from anything else.
    @State private var areLooksBroken = false

    private var overview: Overview { project.overview }

    var body: some View {
        VStack(spacing: 0) {
            OverviewHeader(project: project, close: close)
            ScrollViewReader { list in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // While all are moved, every finger in the list is for them. The tile behind the Shots still goes on with the search.
                        if let problem = project.searchProblem, !overview.isMoving || overview.kind != .all { SearchProblemWords(project: project, problem: problem) }
                        if overview.kind == .similar { looksPanel }
                        // A heading has room of its own above its words.
                        tiles.padding(.top, overview.kind == .similar ? -4 : 0)
                        if typeSize.isAccessibilitySize, !overview.isActive { openButton }
                    }
                    .padding(EdgeInsets(top: 8, leading: 16, bottom: 8 + (overview.message == nil ? 0 : topHeight), trailing: 16))
                    // Fingers can move all Shots everywhere, also below a few pictures.
                    .frame(minHeight: space.height, alignment: .top)
                    .overlay { if overview.canDrag { FingersView(moving: overview.moving, isOnList: true) } }
                    .coordinateSpace(.named(Self.list))
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
                .onScrollGeometryChange(for: CGRect.self) { CGRect(x: 0, y: $0.contentOffset.y + $0.contentInsets.top, width: 1, height: $0.containerSize.height) } action: {
                    overview.moving.seen = ($1.minY, $1.height)
                }
                .onScrollPhaseChange { overview.listIsBusy($1 != .idle) }
                .modifier(Going(overview: overview, list: list, height: space.height))
            }
            .overlay(alignment: .bottom) {
                onTop.padding(.bottom, 10).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topHeight = $0 }
            }
            bottom
        }
        .foregroundStyle(.text)
        .background(.ground)
        .accessibilityAction(.escape) { if overview.isSorting { overview.stopSorting() } else if overview.isActive { overview.finish() } else { close() } }
        .onAppear { project.drawShots() }
        .task(id: project.returns) { await project.prepareEditor() }
        .task(id: Looking(shots: overview.kind == .similar ? project.project.comparable() : nil, returns: project.returns)) { await look() }
    }

    // MARK: Looks

    private struct Looking: Equatable {
        /// Nil if nobody needs them.
        let shots: [Range<Int>]?
        let returns: Int
    }

    private func look() async {
        guard overview.kind == .similar else { return }
        areLooksBroken = false
        do { try await project.looks.complete() } catch {
            guard !Task.isCancelled else { return }
            Logger.app.error("looks: \(error.logText, privacy: .public)")
            areLooksBroken = true
        }
    }

    @ViewBuilder private var looksPanel: some View {
        if areLooksBroken {
            VStack(alignment: .leading, spacing: 6) {
                Text("Weitere ähnliche Shots lassen sich gerade nicht suchen.").lettering(.body)
                Button("Noch einmal versuchen") { Task { await look() } }.buttonStyle(.wide(.plain))
            }
        } else if project.isUnfinished && project.searchProblem == nil || project.looks.done < project.looks.count {
            LooksPanel(looks: project.looks)
        }
    }

    // MARK: The Shots

    nonisolated private static let list = "shots"

    /// Everything in order of time, or one after the other the Groups and what belongs to none.
    private struct Part: Identifiable {
        let id: String
        var group: ShotGroup?
        /// Their indices.
        let shots: [Int]
    }

    private var parts: [Part] {
        let shots = project.project.shots
        guard overview.kind == .similar else { return [Part(id: overview.rest, shots: Array(shots.indices))] }
        let groups = overview.groups.map { group in Part(id: group.letter, group: group, shots: group.shots.compactMap { shots.index(at: $0) }) }
        let grouped = Set(groups.flatMap(\.shots)), others = shots.indices.filter { !grouped.contains($0) }
        return groups + (others.isEmpty && !project.isUnfinished ? [] : [Part(id: overview.rest, shots: others)])
    }

    /// Between two rows in "Ähnliche". The tutorial shows the same.
    static let groupSpacing: CGFloat = 12

    private var tiles: some View {
        let (overview, moving, parts) = (overview, overview.moving, parts)
        let (picked, shots) = (overview.picked, project.project.shots)
        return LazyVGrid(
            columns: Array(repeating: GridItem(spacing: 10, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4),
            spacing: overview.kind == .similar ? Self.groupSpacing : 14, pinnedViews: .sectionHeaders
        ) {
            ForEach(parts) { part in
                let count = part.group.map { picked.intersection($0.shots).count } ?? 0
                Section {
                    ForEach(part.shots.map { (index: $0, shot: shots[$0], place: ShotPlace(part: part.id, shot: shots[$0].start)) }, id: \.place) { index, shot, place in
                        tile(index, shot, part.group, place, isPicked: picked.contains(shot.start), isOut: count > 0)
                    }
                    if project.isUnfinished, part.id == parts.last?.id {
                        searchTile.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.list)) } action: { if part.id == overview.rest { moving.places.setSearch($0) } }
                    }
                } header: {
                    if overview.kind == .similar { heading(part, count) }
                }
            }
        }
        // Without them there is no heading either.
        .onChange(of: overview.kind, initial: true) { if overview.kind != .similar { moving.heading = 0 } }
        .onChange(of: project.isUnfinished) { if !project.isUnfinished { moving.places.setSearch(nil) } }
    }

    private func heading(_ part: Part, _ count: Int) -> some View {
        Group {
            if let group = part.group {
                GroupHeading(group: group, picked: count) { overview.tapAll(of: group) }
            } else {
                HeadingWords(name: project.isUnfinished ? "Bisher ohne ähnliche" : "Ohne ähnliche", count: part.shots.count)
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        // It stays at the top while its Shots go by below it. The line around those right below it stays free.
        .background { Color.ground.padding(EdgeInsets(top: 0, leading: -16, bottom: 5, trailing: -16)) }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [moving = overview.moving] in moving.heading = $0 }
        // Its Shots follow without the distance of two rows.
        .padding(.bottom, -Self.groupSpacing)
    }

    private func tile(_ index: Int, _ shot: Shot, _ group: ShotGroup?, _ place: ShotPlace, isPicked: Bool, isOut: Bool) -> some View {
        let (overview, moving) = (overview, overview.moving)
        let (ratio, isMoving) = (project.project.targetRatio.value, overview.isMoving)
        let stays = isMoving && overview.kind == .all && shot.isChangedByHand
        let line: ShotTile.Line? = isPicked ? .picked : overview.flashed == shot.start ? .flashed : isOut ? .out : nil
        let isShown = isMoving && overview.kind == .single && overview.shown == index
        return Button { if overview.kind == .all { if !isMoving { open(.shot(index)) } } else { overview.tap(shot.start) } } label: {
            ShotTile(
                project: project, shot: shot, number: index + 1, line: line, stays: stays,
                note: stays || isMoving && line == .out ? .stays : isShown ? .shown : nil, group: group.map { "Gruppe \($0.letter)" }
            )
        }
        .buttonStyle(.tap)
        .accessibilityRemoveTraits(isMoving && overview.kind == .all ? .isButton : [])
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .modifier(MovingByVoice(moving: isPicked && overview.canDrag && !isMoving ? moving : nil, shot: shot.start))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.list)) } action: { tile in
            // One that has gone to another part of the list may still tell where it was laid out last.
            guard overview.place(of: shot.start) == place else { return }
            // The picture is at the top of its tile and as wide.
            moving.places.set(CGRect(x: tile.minX, y: tile.minY, width: tile.width, height: tile.width / ratio), of: shot.start)
            moving.tile = tile.height
        }
    }

    private var searchTile: some View {
        VStack(alignment: .leading, spacing: 5) {
            SearchTile(project: project, ring: 34).aspectRatio(project.project.targetRatio.value, contentMode: .fit)
            if project.searchProblem == nil { Text("sucht").lettering(.shotLength).foregroundStyle(.muted).accessibilityHidden(true) }
        }
    }

    /// On the end of the list, one at a time.
    @ViewBuilder private var onTop: some View {
        if let notice = project.notice.text {
            NoticeLabel(notice: project.notice, text: notice)
        } else if let message = overview.message {
            LastingMessage(overview: overview, message: message)
        } else if let hint = overview.hint, !overview.isSorting {
            MessageBubble { Text(hint) }
        }
    }

    // MARK: What can be done

    @ViewBuilder private var bottom: some View {
        if overview.isSorting {
            SortPanel(project: project)
        } else if overview.isMoving {
            runPanel.padding(.horizontal, 16).padding(.vertical, 8)
            MovingPanel(project: project, width: space.width)
        } else {
            VStack(spacing: 8) {
                runPanel.padding(.horizontal, 16)
                if typeSize >= .xxLarge {
                    // Beside each other there is no room for them.
                    ScrollView(.horizontal) { HStack(spacing: 8) { cards }.fixedSize().padding(.horizontal, 16) }.scrollIndicators(.hidden)
                } else {
                    cards.modifier(ThreeCards()).padding(.horizontal, 16)
                }
                if !typeSize.isAccessibilitySize || overview.isActive { openButton.padding(.horizontal, 16) }
            }
            .padding(.vertical, 10)
            .overlay(alignment: .top) { Color.line.frame(height: 1) }
        }
    }

    /// It never moves the card that started it: a second tap must not land on "Abbrechen".
    @ViewBuilder private var runPanel: some View {
        if let run = project.autoframing.run { RunPanel(project: project, run: run).dynamicTypeSize(...DynamicTypeSize.accessibility1) }
    }

    @ViewBuilder private var cards: some View {
        let (run, has) = (project.autoframing.run, overview.hasTarget)
        let waits = overview.kind == .all && project.autoframing.waits(for: .all)
        let sorts = overview.kind == .similar && Overview.dragsAtOnce
        Group {
            if sorts {
                card(.iconSort, "Umordnen", "In eine andere Gruppe", action: overview.startSorting).disabled(!has || overview.targets.isEmpty)
            } else {
                card(.iconMove, "Verschieben", overview.kind == .all ? "Alle Shots zusammen" : "Die gewählten Shots", action: overview.startMoving).disabled(!has)
            }
        }
        .background(.panel, in: .rect(cornerRadius: Look.radius))
        HStack(spacing: 0) {
            card(.iconAutoframe, "Autoframe", waits ? "Wenn alle Schnitte gefunden sind" : overview.kind == .all ? "Setzt ihn für dich in allen Shots" : "Setzt ihn für dich in den gewählten Shots", isWaiting: waits, action: overview.autoframe)
                .disabled(!has)
            Color.line.frame(width: 1).padding(.vertical, 13)
            AttentionForAllButton(autoframing: project.autoframing)
        }
        .background(.panel, in: .rect(cornerRadius: Look.radius))
        // One that waits says why.
        .disabled(run != nil && !waits)
        .opacity(run == nil || waits ? 1 : 0.4)
        card(.iconReset, "Zurücksetzen", overview.kind == .all ? "Alle Ausschnitte wieder in die Mitte" : "Die gewählten Ausschnitte wieder in die Mitte", action: overview.reset)
            .disabled(!has || !overview.canReset)
            .background(.panel, in: .rect(cornerRadius: Look.radius))
    }

    /// - Parameter detail: only for VoiceOver.
    /// - Parameter isWaiting: it looks like a `Pill` that waits.
    private func card(_ icon: ImageResource, _ title: LocalizedStringKey, _ detail: LocalizedStringKey, isWaiting: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Icon(icon)
                Text(title).lettering(.cardTitle).lineLimit(1).minimumScaleFactor(0.7)
            }
            .opacity(isWaiting ? 0.75 : 1)
            .foregroundStyle(isWaiting ? .muted : .text)
            .padding(.horizontal, typeSize >= .xxLarge ? 14 : 4).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity)
        }
        .buttonStyle(DimmedStyle())
        .accessibilityLabel(Text("\(Text(title)), \(Text(detail))"))
    }

    private var openButton: some View {
        HStack(spacing: 8) {
            Button { if let index = overview.named { open(.shot(index)) } else { open(.start) } } label: {
                Icon(.iconPlay)
                if let index = overview.named { Text("Shot \(index + 1) öffnen") } else { Text("Von vorn ansehen") }
            }
            .buttonStyle(.wide(.plain))
            if overview.kind == .similar, !Overview.dragsAtOnce, overview.isActive {
                Button(action: overview.startSorting) {
                    Icon(.iconSort)
                    Text("Umordnen")
                }
                .buttonStyle(.wide(.plain)).fixedSize(horizontal: true, vertical: false)
                .disabled(overview.targets.isEmpty)
            }
        }
    }

    private func open(_ entry: OpenProject.Entry) { Task { await project.openEditor(at: entry) } }
}

/// The middle one has a second button.
private struct ThreeCards: ViewModifier {
    func body(content: Content) -> some View { Columns { content }.fixedSize(horizontal: false, vertical: true) }

    private struct Columns: Layout {
        private static let shares: [CGFloat] = [1, 1.42, 1], spacing: CGFloat = 8

        private func widths(_ width: CGFloat) -> [CGFloat] {
            Self.shares.map { max(0, width - Self.spacing * 2) * $0 / Self.shares.reduce(0, +) }
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = proposal.width ?? 300
            let heights = zip(subviews, widths(width)).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
            return CGSize(width: width, height: heights.max() ?? 0)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            var x = bounds.minX
            for (view, width) in zip(subviews, widths(bounds.width)) {
                view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
                x += width + Self.spacing
            }
        }
    }
}

/// Like `tap`, and paler if it cannot be tapped.
private struct DimmedStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View { TapStyle().makeBody(configuration: configuration).opacity(isEnabled ? 1 : 0.4) }
}

/// Which tile of the list it is. The part belongs to it: a lazy grid that finds the same tile in another section keeps it as it
/// was drawn in the first one, and it never changes again.
private struct ShotPlace: Hashable {
    let part: String
    /// Its first frame.
    let shot: Int
}

extension Overview {
    /// The part with the Shots that are in no Group, or with all of them.
    fileprivate var rest: String { kind == .similar ? "others" : "all" }

    fileprivate func place(of shot: Int) -> ShotPlace {
        ShotPlace(part: (kind == .similar ? group(of: shot)?.letter : nil) ?? rest, shot: shot)
    }
}

/// Scrolls the list to what `Overview` wants to show.
private struct Going: ViewModifier {
    let overview: Overview
    let list: ScrollViewProxy
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onChange(of: overview.goal?.number) {
                switch overview.goal?.goal {
                case .shot(let start): go { list.scrollTo(overview.place(of: start), anchor: .center) }
                case .group(let group) where !overview.moving.isSeen(group):
                    go { list.scrollTo(overview.place(of: group.shots[0]), anchor: overview.moving.anchor(at: overview.moving.heading)) }
                default: break
                }
            }
            // Also when the panel with the picture comes and takes some of the room.
            .onChange(of: overview.isMoving && overview.kind == .single ? [CGFloat(overview.shown ?? 0), height] : nil) { _, place in
                guard place != nil, let index = overview.shown else { return }
                go { list.scrollTo(overview.place(of: overview.start(of: index))) }
            }
            // Groups above have more Shots now. What was seen stays where it was.
            .onChange(of: overview.groups) {
                if let anchor = overview.anchor { list.scrollTo(overview.place(of: anchor.shot), anchor: overview.moving.anchor(at: anchor.place)) }
            }
    }

    private func go(_ change: () -> Void) { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25), change) }
}
