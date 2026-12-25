// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The first piece of the Proxy is made, or the editor opens behind this screen. The search goes on in the editor.
struct SearchScreen: View {
    let project: OpenProject
    let cancel: () -> Void

    var body: some View {
        Page { _ in
            VStack(alignment: .leading, spacing: 8) {
                Title("Gleich kannst du loslegen")
                FileName(project.project.name)
            }
            VStack(alignment: .leading, spacing: 12) {
                ProgressBar(fraction: project.sharePrepared)
                Text("Die ersten Sekunden werden vorbereitet").lettering(.body).foregroundStyle(.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(Texts.percent(project.sharePrepared))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("progress")
        } bottom: {
            Note("Die übrigen Schnitte sucht die App nebenher, während du schon schaust und Ausschnitte setzt.")
            Button("Abbrechen", action: cancel).buttonStyle(.wide(.quiet))
        }
        // Again when the app comes back, if the background got in between.
        .task(id: project.returns) { await project.prepareEditor() }
    }
}
