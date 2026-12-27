// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

#if DEBUG
import AVFoundation
import ReframeCore
import SwiftUI
import Synchronization

/// What the UI tests replace, because it belongs to the system or to the outside world. Not in the app that ships.
enum TestHooks {
    private static func value(_ name: String) -> String? { ProcessInfo.processInfo.environment["REFRAME_" + name] }

    /// Every test has a Library of its own.
    static var library: URL? { value("LIBRARY").map { URL(filePath: $0, directoryHint: .isDirectory) } }

    /// Every test begins without settings. They stay from one start of the app to the next.
    static var settings: UserDefaults? { library.flatMap { UserDefaults(suiteName: $0.deletingLastPathComponent().lastPathComponent) } }

    /// Instead of the picker of Files.
    static var file: URL? { value("FILE").map { URL(filePath: $0, directoryHint: .notDirectory) } }

    /// The smallest iPhone, on a larger one. The value is its width, and "HEIGHT" its height without the bar with the time.
    static var size: CGSize? {
        let height = value("HEIGHT").flatMap(Double.init) ?? 647
        return value("SMALL").flatMap(Double.init).map { CGSize(width: $0, height: height) }
    }

    /// No test begins with the tutorial, except those that ask for it: it would lie over the first screen of all of them.
    static var showsTutorial: Bool { library == nil || value("TUTORIAL") != nil }

    /// Its cards as they are with "Reduce Motion", which a test cannot set.
    static var isTutorialStill: Bool { value("STILL") != nil }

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
        // As it comes from Photos.
        case "fullLoading": throw NSError(domain: "NSItemProviderErrorDomain", code: -1000, userInfo: [NSUnderlyingErrorKey: CocoaError(.fileWriteOutOfSpace)])
        default: break
        }
    }

    /// iOS takes the decoder away while a video is checked, by itself as often as the app tries, and once more. Or less
    /// often, while the video of a Project is opened.
    @MainActor static func takeDecoderAway(during stall: String = "decoder", times: Int = 4) throws {
        guard value("STALL") == stall, taken < times else { return }
        taken += 1
        throw SourceError.readFailed(frame: 0, underlying: NSError(domain: AVFoundationErrorDomain, code: -11847))
    }

    @MainActor private static var taken = 0

    /// An import ends some seconds later ("imported"), or a Project opens later ("opening"): time to leave the app or for a
    /// second tap. The app keeps running that long in the background too.
    @MainActor static func stayInBackground(during stall: String) async {
        guard value("STALL") == stall else { return }
        let time = UIApplication.shared.beginBackgroundTask()
        try? await Task.sleep(for: .seconds(6))
        Task {
            try? await Task.sleep(for: .seconds(6))
            UIApplication.shared.endBackgroundTask(time)
        }
    }

    /// The opening of a video stands still until it is broken off. That happens once in each start of the app.
    @MainActor static func holdOpening() async {
        guard value("STALL") == "video", !wasOpeningHeld else { return }
        wasOpeningHeld = true
        try? await Task.sleep(for: .seconds(600))
    }

    @MainActor private static var wasOpeningHeld = false

    /// The search stands still after so many frames until it is cancelled or there is a file at the place to go on. That
    /// happens once in each start of the app.
    static func holdSearch(after frames: Int) {
        guard let hold = value("HOLD").flatMap(Int.init), frames >= hold, wasHeld.withLock({ held in defer { held = true }; return !held }) else { return }
        while !Task.isCancelled, !(value("GO_ON").map(FileManager.default.fileExists) ?? false) { usleep(20000) }
    }

    /// The video cannot be read after so many frames, once in each start of the app. Or iOS takes the decoder away there
    /// every time, until there is a file at the place to go on.
    @MainActor static func breakSearch(after frames: Int) throws {
        guard let end = value("BREAK").flatMap(Int.init), frames >= end else { return }
        if value("STALL") == "searching" {
            if value("GO_ON").map(FileManager.default.fileExists) ?? false { return }
            throw SourceError.readFailed(frame: frames, underlying: NSError(domain: AVFoundationErrorDomain, code: -11847))
        }
        guard !wasBroken else { return }
        wasBroken = true
        throw SourceError.readFailed(frame: frames, underlying: nil)
    }

    @MainActor private static var wasBroken = false

    /// As if this iPhone could not play and search at the same time.
    static var brakesSearch: Bool { value("BRAKE") != nil }

    /// The export stands still after so many frames until it is cancelled, long enough before that to say how long it
    /// takes. That happens once in each start of the app.
    static func holdExport(after frames: Int) {
        guard let hold = value("HOLD_EXPORT").flatMap(Int.init), !wasExportHeld.withLock({ $0 }) else { return }
        if frames == hold { sleep(5) }
        guard frames > hold else { return }
        wasExportHeld.withLock { $0 = true }
        while !Task.isCancelled { usleep(20000) }
    }

    /// Autoframe stands still after so many Shots until it is cancelled or there is a file at this place.
    static func holdAutoframe(after shots: Int) {
        guard let hold = value("HOLD_AUTOFRAME").flatMap(Int.init), shots == hold, let sign = value("AUTOFRAME_GO_ON") else { return }
        while !Task.isCancelled, !FileManager.default.fileExists(atPath: sign) { usleep(20000) }
    }

    /// The same for a Movement that was found for a Shot.
    static func holdMovement() async {
        guard value("HOLD_AUTOFRAME") != nil, let sign = value("AUTOFRAME_GO_ON") else { return }
        while !Task.isCancelled, !FileManager.default.fileExists(atPath: sign) { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// Time to go on to the export.
    static func openPreviewSlowly() async {
        if value("STALL") == "preview" { try? await Task.sleep(for: .seconds(5)) }
    }

    /// Photos takes its time: until there is a file at this place. A copy of what Photos gets is left next to it.
    static func holdSaving(of film: URL) async {
        guard let sign = value("HOLD_SAVING") else { return }
        while !FileManager.default.fileExists(atPath: sign) { try? await Task.sleep(for: .milliseconds(100)) }
        try? FileManager.default.copyItem(at: film, to: URL(filePath: sign + ".mp4"))
    }

    /// Somebody who leaves the app before a hold is reached must not run into it afterwards.
    static func holdNothingMore() {
        wasHeld.withLock { $0 = true }
        wasExportHeld.withLock { $0 = true }
    }

    /// How often something was drawn or loaded, for a test that finds it in a file at this place: after every drag in the
    /// overview, and whenever an overlay was drawn.
    @MainActor static func count(_ what: String) { if value("COUNTS") != nil { counts[what, default: 0] += 1 } }

    @MainActor static func saveCounts() {
        guard let file = value("COUNTS") else { return }
        try? JSONEncoder().encode(counts).write(to: URL(filePath: file), options: .atomic)
    }

    @MainActor private static var counts: [String: Int] = [:]

    private static let wasHeld = Mutex(false)
    private static let wasExportHeld = Mutex(false)
}
#endif
