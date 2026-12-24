// Shotwise. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import MeasureKit
import SwiftUI

@main
struct MeasureApp: App {
    @State private var model = MeasureModel()

    var body: some Scene {
        WindowGroup {
            MeasureView(model: model).task { await model.prepare() }
        }
    }
}

struct MeasureView: View {
    @Bindable var model: MeasureModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Shotwise: Messen").font(.title.bold())
            Text("Tippe auf den Knopf und wechsle gleich zum Home-Bildschirm. Öffne die App nach drei Minuten "
                + "wieder und lass sie dann offen, am besten am Ladekabel.")
                .foregroundStyle(.secondary)
            Toggle("Langer Lauf: 40 Minuten 4K", isOn: $model.includesLongRun).disabled(model.stage != .ready)

            if model.canContinue {
                button("Weiter messen", prominent: true) { model.start(over: false) }
                button("Neu messen", prominent: false) { model.start(over: true) }
            } else {
                button("Messen", prominent: true) { model.start(over: true) }
            }

            HStack(spacing: 8) {
                if model.stage != .ready { ProgressView() }
                Text(model.status)
            }

            if let report = model.report {
                ScrollView {
                    Text(report.text)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ShareLink("Bericht teilen", item: report.text)
            } else {
                Spacer()
            }
        }
        .padding()
        .tint(.primary)
    }

    @ViewBuilder
    private func button(_ title: String, prominent: Bool, _ action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                .foregroundStyle(prominent ? Color(.systemBackground) : .primary)
        }
        .disabled(model.stage != .ready)
        if prominent { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
    }
}
