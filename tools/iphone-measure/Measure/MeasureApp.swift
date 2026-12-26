// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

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
        if let call = model.call {
            Text(call).font(.system(size: 44, weight: .bold)).minimumScaleFactor(0.5)
                .foregroundStyle(.white).padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.orange)
        } else if model.needsTap {
            Button { model.tap() } label: {
                Text("Hier tippen, dann geht es weiter").font(.system(size: 44, weight: .bold)).padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent).padding()
        } else { page }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Open Reframe: Messen").font(.title.bold())
            Text("Tippe auf den Knopf und warte, bis die App dich zum Home-Bildschirm schickt. Öffne sie nach drei "
                + "Minuten wieder und lass sie dann offen, am besten am Ladekabel.")
                .foregroundStyle(.secondary)
            button("Alles für den Hintergrund, 8 Minuten", prominent: false) { model.startEverything(over: true) }
            button("Nur die Suche nach Schnitten, 3 Minuten", prominent: false) { model.startSearch(over: true) }
            Toggle("Langer Lauf: 40 Minuten 4K", isOn: $model.includesLongRun).disabled(model.stage != .ready)

            if model.canContinue {
                button("Weiter messen", prominent: true) { model.goOn() }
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
    }

    @ViewBuilder
    private func button(_ title: String, prominent: Bool, _ action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .disabled(model.stage != .ready)
        if prominent { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
    }
}
