// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// Playing and dragging come before the search for Cuts. Whether that needs a brake is only seen on an iPhone: as long as it
/// decodes both without leaving out pictures, a search that goes on is better. This is the one place to decide it.
enum SearchPriority {
    #if DEBUG
    static let playerNeedsBrake = TestHooks.brakesSearch
    #else
    static let playerNeedsBrake = false
    #endif
}
