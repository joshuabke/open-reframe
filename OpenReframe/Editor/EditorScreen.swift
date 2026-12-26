// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// One Shot after the other, with the picture as large as possible. What is used all the time is at the bottom, where the
/// thumb reaches it.
struct EditorScreen: View {
    let project: OpenProject
    let editing: Editing
    @State private var sheet: Sheet?
    @State private var isChoosingOverlay = false

    private enum Sheet: String, Identifiable {
        case more, cut, similar
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Header(icon: .iconGrid, name: "Alle Shots", back: project.showOverview) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("Shot \(editing.index + 1)").lettering(.header)
                    ShotCount(project: project).lettering(.headerDetail).foregroundStyle(.muted)
                }
            } buttons: {
                HeaderButton(icon: .iconUndo, name: "Rückgängig", action: editing.undo).disabled(!project.canUndo)
                HeaderButton(icon: .iconRedo, name: "Wiederholen", action: editing.redo).disabled(!project.canRedo)
                HeaderButton(icon: .iconMore, name: "Mehr") { open(.more) }
                Pill(name: "Export", isWaiting: project.isUnfinished, action: project.openExport)
            }
            picture
            ShotStrip(project: project, editing: editing).padding(.top, 4)
            ModeRow(editing: editing) { open(.cut) }
        }
        .foregroundStyle(.text)
        .background(.ground)
        .accessibilityAction(.escape, project.showOverview)
        .modifier(OverlayChoosing(editing: editing, isChoosing: $isChoosingOverlay))
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .more: MoreSheet(editing: editing, openScissors: { self.sheet = .cut }, openSimilar: { self.sheet = .similar })
            case .cut: CutSheet(editing: editing)
            case .similar: SimilarSheet(editing: editing)
            }
        }
    }

    private func open(_ sheet: Sheet) {
        editing.pause()
        editing.dropDragging()
        self.sheet = sheet
    }

    // MARK: The picture

    private var picture: some View {
        ZStack {
            Color.stage
            PictureView(
                editing: editing, project: project.project, look: editing.look, overlay: editing.shownOverlay,
                isDragging: editing.isDragging, isMovement: editing.isMovementOpen, end: editing.end
            )
                .modifier(CropByVoice(
                    name: editing.nameOfCrop, zoom: editing.zoom, crop: editing.cropToMove,
                    move: editing.move, zoomBy: editing.zoom(by:), reset: editing.resetZoom
                ))
                .accessibilityIdentifier("picture")
        }
        .overlay(alignment: .top) { EndTag(editing: editing) }
        .overlay(alignment: .topLeading) { zoomChip }
        .overlay(alignment: .bottom) {
            VStack(spacing: 6) {
                // Beside each other, so that no message covers the buttons or moves them away from the thumb.
                HStack(alignment: .bottom, spacing: 0) {
                    messages.frame(maxWidth: .infinity)
                    buttons.padding(.trailing, 4).modifier(HiddenWhileDragging(editing: editing))
                }
                PlayBar(editing: editing).modifier(HiddenWhileDragging(editing: editing))
            }
        }
        .overlay { if editing.player.isBroken { broken } }
    }

    /// The zoom in numbers, as soon as there is some. A tap sets it back.
    @ViewBuilder private var zoomChip: some View {
        if editing.isZooming || abs(editing.zoom - 1) >= 0.01 {
            Button(action: editing.resetZoom) {
                Text(verbatim: Texts.zoom(editing.zoom)).lettering(.overPicture)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 32)
                    .background(.onFrame.opacity(0.72), in: .rect(cornerRadius: 9))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.tap)
            .foregroundStyle(.overPicture)
            .padding(EdgeInsets(top: 4, leading: 8, bottom: 0, trailing: 0))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityLabel("Zoom \(Texts.zoom(editing.zoom)), tippen setzt zurück")
        }
    }

    private var messages: some View {
        VStack(spacing: 6) {
            words
            if let problem = project.searchProblem {
                SearchProblemMessage(project: project, problem: problem).modifier(HiddenWhileDragging(editing: editing))
            }
            if let run = project.autoframing.run {
                RunMessage(project: project, run: run).modifier(HiddenWhileDragging(editing: editing))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    /// For the thumb, right above the bar. The one that is not always there is at the top, so the others stay where they are.
    private var buttons: some View {
        VStack(spacing: 2) {
            if editing.canShowOverlay { OverlayButton(editing: editing, isChoosing: $isChoosingOverlay) }
            PictureButton(icon: .iconReset, action: editing.centre).disabled(!editing.canCentre).accessibilityLabel("Ausschnitt zurücksetzen")
            lookButton
        }
        .anchorPreference(key: OverlayChoosing.Place.self, value: .bounds) { $0 }
    }

    private var lookButton: some View {
        let isWhole = editing.look == .whole
        return PictureButton(icon: isWhole ? .iconFinished : .iconWhole) { editing.look = isWhole ? .finished : .whole }
            .accessibilityLabel(isWhole ? "Fertiges Bild zeigen" : "Ganzes Bild zeigen")
    }

    @ViewBuilder private var words: some View {
        if let notice = project.notice.text {
            NoticeLabel(text: notice)
        } else if let message = editing.message {
            HStack(spacing: 8) {
                switch message {
                case .edge:
                    Icon(.iconEdge, size: 18)
                    Text("Hier endet das Bild")
                case .soft(let pixels, let wanted):
                    Icon(.iconPixels, size: 18)
                    Text("Wird weicher: \(String(pixels)) statt \(String(wanted)) Pixel breit")
                case .unsure(let reason):
                    PenMark(kind: .unsure, size: 19)
                    Text(verbatim: reason).accessibilityLabel("Autoframe war hier unsicher: \(reason)")
                case .limited(let limit):
                    if limit == .edge { Icon(.iconEdge, size: 18) }
                    Text(limit.words)
                case .searching:
                    Text("Sucht eine Bewegung, die passt")
                case .howToMove:
                    Text("Zieh Start und Ende dorthin, wo du sie haben willst. Mit zwei Fingern änderst du die Größe.")
                case .waiting:
                    WaitingWords(project: project)
                }
            }
            .lettering(.message)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .foregroundStyle(.overPicture)
            .background(.message, in: .rect(cornerRadius: 10))
            .padding(.horizontal, 14)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
        }
    }

    private var broken: some View {
        VStack(spacing: 12) {
            Text("Die Vorschau ist stehen geblieben.").lettering(.body)
            Button("Neu laden", action: editing.player.reload).buttonStyle(.wide(.plain)).fixedSize()
        }
        .foregroundStyle(.overPicture)
        .environment(\.colorScheme, .dark)
    }
}

/// So that nothing covers the picture that is being placed.
private struct HiddenWhileDragging: ViewModifier {
    let editing: Editing

    func body(content: Content) -> some View {
        content.opacity(editing.isDragging ? 0 : 1).animation(.easeOut(duration: 0.15), value: editing.isDragging)
    }
}
