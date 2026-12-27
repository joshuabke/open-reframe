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

    /// Seen to the end or skipped. After that it only comes when somebody asks for it.
    static var hasSeenTutorial: Bool {
        get { store.bool(forKey: "hasSeenTutorial") }
        set { store.set(newValue, forKey: "hasSeenTutorial") }
    }

    /// What Autoframe looks at. A Shot that Autoframe has looked at keeps its own choice, see `Shot.attention`.
    static var attention: Attention {
        get { store.string(forKey: "attention") == Attention.people.rawValue ? .people : .movement }
        set { store.set(newValue.rawValue, forKey: "attention") }
    }
}
