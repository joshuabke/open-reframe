// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

@main
struct OpenReframeApp: App {
    var body: some Scene {
        WindowGroup {
            Page { _ in
                Title("Dein Video in einem anderen Format")
            } bottom: {
                Button {} label: { Icon(.iconPhoto); Text("Aus Fotos wählen") }.buttonStyle(.wide(.main))
            }
        }
    }
}
