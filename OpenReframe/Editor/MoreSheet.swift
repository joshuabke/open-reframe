// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// "Mehr": what is needed less often for one Shot.
struct MoreSheet: View {
    let editing: Editing
    let openScissors: () -> Void
    let openSimilar: () -> Void
    /// Shots that look like this one, as soon as all have been looked at.
    @State private var similar: Int?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let index = editing.index, waits = editing.project.autoframing.waits(for: .shot(editing.shot.frames))
        BottomSheet {
            Text("Shot \(index + 1)").lettering(.sheetTitle).padding(.horizontal, 20).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
            Group {
                if editing.isMovementOpen {
                    Button { finish(editing.reverse) } label: {
                        SheetRow(name: "Start und Ende tauschen", detail: "Die Bewegung läuft dann andersherum") { Icon(.iconReverse) }
                    }
                    .padding(.horizontal, 20)
                    Divider().overlay(.line)
                }
                Button { finish(editing.copyPrevious) } label: {
                    SheetRow(name: "Wie vorheriger Shot", detail: index == 0 ? "Das ist der erste Shot" : "Ausschnitt von Shot \(index) übernehmen") { Icon(.iconCopy) }
                }
                .disabled(index == 0)
                .padding(.horizontal, 20)
                Divider().overlay(.line)
                Button(action: openSimilar) {
                    SheetRow(name: "Auf ähnliche Shots anwenden", detail: similarDetail) { Icon(.iconSimilar) }
                }
                .disabled(similar == 0)
                .padding(.horizontal, 20)
                SheetGap()
                Button(action: openScissors) {
                    SheetRow(name: "Teilen oder verbinden", detail: "Falls ein Schnitt fehlt oder zu viel ist") { Icon(.iconScissors) }
                }
                .padding(.horizontal, 20)
                Divider().overlay(.line)
                Toggle(isOn: Binding { editing.isRepeating } set: { editing.setRepeating($0) }) {
                    SheetRow(name: "Shot wiederholen", detail: "Sonst läuft das Video weiter") { Icon(.iconAgain) }
                }
                .toggleStyle(.line)
                .padding(.horizontal, 20)
                SheetGap()
                Button { finish(editing.suggestAgain) } label: {
                    SheetRow(name: "Neuer Vorschlag", detail: waits ? "Wenn das Ende dieses Shots gefunden ist" : "Autoframe nur für diesen Shot") { Icon(.iconSuggest) }
                        .opacity(waits ? 0.6 : 1)
                }
                .padding(.horizontal, 20)
                Divider().overlay(.line)
                Button { finish(editing.centre) } label: {
                    SheetRow(name: "Zurücksetzen", detail: "Ausschnitt wieder in die Mitte") { Icon(.iconReset) }
                }
                .disabled(!editing.canCentre)
                .padding(.horizontal, 20)
            }
            .buttonStyle(.tap)
        }
        // Counted again when there are others to compare with. If it does not work, the next step says so.
        .task(id: editing.project.project.comparable(to: editing.shot.start)) {
            if let found = try? await editing.project.looks.similar(to: editing.shot.start), !Task.isCancelled { similar = found.count }
        }
    }

    private var similarDetail: LocalizedStringKey {
        switch similar {
        case nil: "Welche es sein sollen, wählst du im nächsten Schritt."
        case 0?: "Kein anderer Shot sieht so aus"
        case let count?: "\(count) gefunden. Welche es sein sollen, wählst du im nächsten Schritt."
        }
    }

    private func finish(_ change: () -> Void) {
        dismiss()
        change()
    }
}
