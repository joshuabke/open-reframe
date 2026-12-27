// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// The header of the overview: which Shots it is about. With something picked, or while it moves, also undo and the way out of
/// that; otherwise the way back and the export.
struct OverviewHeader: View {
    let project: OpenProject
    let close: () -> Void

    var body: some View {
        let overview = project.overview
        HeaderLine {
            if !overview.isActive { HeaderButton(icon: .iconLeft, name: "Zurück", action: close) }
            KindChoice(kind: overview.kind, choose: overview.choose)
                .accessibilityLabel(overview.isMoving ? "Verschieben, welche Shots" : "Welche Shots")
                .padding(.leading, overview.isActive ? 10 : 0)
        } buttons: {
            if overview.isActive {
                HeaderButton(icon: .iconUndo, name: "Rückgängig", action: overview.undo).disabled(!project.canUndo)
                HeaderButton(icon: .iconRedo, name: "Wiederholen", action: overview.redo).disabled(!project.canRedo)
                Pill(name: "Fertig", isMain: true, action: overview.finish)
                    .accessibilityLabel(overview.isMoving ? "Fertig, Verschieben beenden" : "Fertig, Auswahl aufheben")
            } else {
                // Not in white: whoever taps "Fertig" twice hits it.
                Pill(name: "Export", isWaiting: project.isUnfinished, action: project.openExport)
            }
        }
    }
}

/// "Alle", "Ähnliche", "Einzeln".
struct KindChoice: View {
    let kind: Overview.Kind
    let choose: (Overview.Kind) -> Void

    var body: some View {
        GeometryReader { space in
            let (width, isNarrow) = (space.size.width, space.size.width < 180)
            HStack(spacing: 0) {
                let first = isNarrow ? 44 : width * 0.8 / 3
                button(.all, "Alle", isNarrow).frame(width: first)
                button(.similar, "Ähnliche", isNarrow).frame(width: max(0, width - first) * 1.15 / 2.2)
                button(.single, "Einzeln", isNarrow)
            }
        }
        .frame(minHeight: 44, maxHeight: 44)
        .background { RoundedRectangle(cornerRadius: 11).fill(.panel).padding(.vertical, 4) }
        .accessibilityElement(children: .contain)
    }

    private func button(_ own: Overview.Kind, _ name: LocalizedStringKey, _ isNarrow: Bool) -> some View {
        let isOn = kind == own
        return Button { choose(own) } label: {
            Text(name).lettering(.kind(isOn: isOn, isNarrow: isNarrow))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
                .foregroundStyle(isOn ? .text : .muted)
                .background { if isOn { RoundedRectangle(cornerRadius: 11).fill(.raised) } }
                .frame(height: 44)
        }
        .buttonStyle(.tap)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
