// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// One Shot after the other, or all at once, with the picture as large as possible.
struct EditorScreen: View {
    let project: OpenProject
    let editing: Editing
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case more, cut, similar
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Header(icon: .iconGrid, name: "Alle Shots", back: project.showOverview) {
                if editing.isAll {
                    Text("Alle Shots").lettering(.header)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("Shot \(editing.index + 1)").lettering(.header)
                        ShotCount(project: project).lettering(.headerDetail).foregroundStyle(.muted)
                    }
                }
            } buttons: {
                HeaderButton(icon: .iconUndo, name: "Rückgängig", action: editing.undo).disabled(!project.canUndo)
                HeaderButton(icon: .iconRedo, name: "Wiederholen", action: editing.redo).disabled(!project.canRedo)
                HeaderButton(icon: .iconMore, name: "Mehr") { open(.more) }
                Pill(name: "Export", isWaiting: project.isUnfinished, action: project.openExport)
            }
            ShotStrip(project: project, editing: editing)
            picture
            ModeRow(editing: editing)
        }
        .foregroundStyle(.text)
        .background(.ground)
        .accessibilityAction(.escape, project.showOverview)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .more: MoreSheet(editing: editing, openScissors: { self.sheet = .cut }, openSimilar: { self.sheet = .similar })
            case .cut: CutSheet(editing: editing)
            case .similar: SimilarSheet(editing: editing)
            }
        }
    }

    private func open(_ sheet: Sheet) {
        if sheet == .more, editing.isAll { return editing.say("Wähle dafür einen einzelnen Shot.") }
        editing.pause()
        editing.selectCurrent()
        self.sheet = sheet
    }

    // MARK: The picture

    private var picture: some View {
        ZStack {
            Color.stage
            PictureView(editing: editing, project: project.project, look: editing.look, isDragging: editing.isDragging)
                .accessibilityElement()
                .accessibilityLabel(editing.isAll ? "Ausschnitt aller Shots" : "Ausschnitt von Shot \(editing.index + 1)")
                .accessibilityValue("Zoom \(Texts.zoom(editing.zoom)), \(place)")
                .accessibilityHint("Streiche nach oben oder unten für den Zoom. Verschieben geht über die Aktionen.")
                .accessibilityAdjustableAction { editing.zoom(by: $0 == .increment ? 0.1 : -0.1) }
                .accessibilityAction(named: "Nach links") { editing.move(x: -0.05, y: 0) }
                .accessibilityAction(named: "Nach rechts") { editing.move(x: 0.05, y: 0) }
                .accessibilityAction(named: "Nach oben") { editing.move(x: 0, y: -0.05) }
                .accessibilityAction(named: "Nach unten") { editing.move(x: 0, y: 0.05) }
                .accessibilityAction(named: "Zoom zurücksetzen") { editing.resetZoom() }
                .accessibilityIdentifier("picture")
        }
        .overlay(alignment: .topLeading) { zoomChip }
        .overlay(alignment: .topTrailing) { lookButton.modifier(HiddenWhileDragging(editing: editing)) }
        .overlay(alignment: .bottom) {
            VStack(spacing: 6) {
                words.dynamicTypeSize(...DynamicTypeSize.accessibility1)
                if let problem = project.searchProblem {
                    SearchProblemMessage(project: project, problem: problem).dynamicTypeSize(...DynamicTypeSize.accessibility1).modifier(HiddenWhileDragging(editing: editing))
                }
                if let run = project.autoframing.run {
                    RunMessage(project: project, run: run).dynamicTypeSize(...DynamicTypeSize.accessibility1).modifier(HiddenWhileDragging(editing: editing))
                }
                PlayBar(editing: editing) { open(.cut) }.modifier(HiddenWhileDragging(editing: editing))
            }
        }
        .overlay { if editing.player.isBroken { broken } }
    }

    /// In words, for VoiceOver.
    private var place: String {
        let crop = project.project.crop(at: editing.shot.start)
        return "Mitte bei \(Texts.percent(crop.cx)) von links und \(Texts.percent(crop.cy)) von oben"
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

    private var lookButton: some View {
        let isWhole = editing.look == .whole
        return Button { editing.look = isWhole ? .finished : .whole } label: {
            Icon(isWhole ? .iconFinished : .iconWhole, size: 24)
                .frame(minWidth: 36, minHeight: 36)
                .background(.onFrame.opacity(0.6), in: .rect(cornerRadius: 10))
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.tap)
        .foregroundStyle(.overPicture)
        .padding(4)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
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
                case .all:
                    Text("Verschiebt den Ausschnitt im ganzen Video. Shots, die du einzeln geändert hast, bleiben.")
                case .stays(let number):
                    Text("Shot \(number) hast du einzeln geändert, er bleibt so.")
                case .unsure(let reason):
                    PenMark(kind: .unsure, size: 19)
                    Text(verbatim: reason).accessibilityLabel("Autoframe war hier unsicher: \(reason)")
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
