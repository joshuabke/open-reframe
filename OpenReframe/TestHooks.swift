// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

#if DEBUG
import ReframeCore
import SwiftUI

/// What the UI tests replace, because it belongs to the system or to the outside world. Not in the app that ships.
enum TestHooks {
    private static func value(_ name: String) -> String? { ProcessInfo.processInfo.environment["REFRAME_" + name] }

    /// Every test has a Library of its own.
    static var library: URL? { value("LIBRARY").map { URL(filePath: $0, directoryHint: .isDirectory) } }

    /// Instead of the picker of Files.
    static var file: URL? { value("FILE").map { URL(filePath: $0, directoryHint: .notDirectory) } }

    /// The smallest iPhone, on a larger one.
    static var size: CGSize? { value("SMALL") == nil ? nil : CGSize(width: 375, height: 647) }

    /// Dark or light, whatever the simulator is set to.
    static var look: ColorScheme? { value("LOOK").map { $0 == "light" ? .light : .dark } }

    /// A video in iCloud that does not arrive.
    @MainActor static func stall(_ show: (Double) -> Void) async throws {
        switch value("STALL") {
        case "iCloud":
            show(0.35)
            try await Task.sleep(for: .seconds(600))
        case "offline": throw URLError(.notConnectedToInternet)
        case "full": throw LibraryError.diskFull(needed: 3_400_000_000)
        default: break
        }
    }
}
#endif
