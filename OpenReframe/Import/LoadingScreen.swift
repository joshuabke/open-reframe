// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// The video is on its way: from iCloud, from Photos or from a drive.
struct LoadingScreen: View {
    let importing: Importing
    let cancel: () -> Void

    var body: some View {
        Page { _ in
            VStack(alignment: .leading, spacing: 8) {
                Title("Video wird geladen")
                if let name = importing.name { FileName(name) }
            }
            ProgressBlock(fraction: importing.fraction, left: importing.place == .iCloud ? "aus iCloud" : "")
        } bottom: {
            switch importing.place {
            case .iCloud: Note("Das Video liegt noch in iCloud. iOS holt es zuerst auf dein Handy.")
            // Photos does not say where the video is.
            case .photos: Note("Liegt das Video noch in iCloud, holt iOS es zuerst auf dein Handy.")
            case .here: EmptyView()
            }
            Button("Abbrechen", action: cancel).buttonStyle(.wide(.quiet))
        }
        .keepsScreenOn()
    }
}

/// The user's file name under a title.
struct FileName: View {
    let name: String

    init(_ name: String) { self.name = name }

    var body: some View {
        Text(verbatim: name).lettering(.body).foregroundStyle(.muted).lineLimit(3).truncationMode(.middle)
    }
}

extension View {
    /// As long as this view is there, the iPhone does not lock itself.
    func keepsScreenOn() -> some View {
        onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
