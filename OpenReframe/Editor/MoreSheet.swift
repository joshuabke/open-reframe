// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// "Mehr": what is needed less often for one Shot.
struct MoreSheet: View {
    let editing: Editing
    let openScissors: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let index = editing.index
        BottomSheet {
            Text("Shot \(index + 1)").lettering(.sheetTitle).padding(.horizontal, 20).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
            Group {
                Button { finish(editing.copyPrevious) } label: {
                    SheetRow(name: "Wie vorheriger Shot", detail: index == 0 ? "Das ist der erste Shot" : "Ausschnitt von Shot \(index) übernehmen") { Icon(.iconCopy) }
                }
                .disabled(index == 0)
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
                Button { finish(editing.centre) } label: {
                    SheetRow(name: "Zurücksetzen", detail: "Ausschnitt wieder in die Mitte") { Icon(.iconReset) }
                }
                .padding(.horizontal, 20)
            }
            .buttonStyle(.tap)
        }
    }

    private func finish(_ change: () -> Void) {
        dismiss()
        change()
    }
}
