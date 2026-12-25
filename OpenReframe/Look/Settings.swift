// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import ReframeCore

/// What stays as it is when the app is closed, and belongs to no Project.
enum Settings {
    private static var store: UserDefaults {
        #if DEBUG
        TestHooks.settings ?? .standard
        #else
        .standard
        #endif
    }

    static var overlay: AppOverlay? {
        get { store.string(forKey: "overlay").flatMap(AppOverlay.init) }
        set { store.set(newValue?.rawValue, forKey: "overlay") }
    }
}
