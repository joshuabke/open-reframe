// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import os
import XCTest

/// Starts the app with a Library of its own and lays the screens down as pictures, for a look next to the mockups.
///
/// No test is `async`: XCTest ends the others with their first failure, but an async one goes on, taps, and lets the app go
/// on too. Then nobody can tell any more what was on screen. For async work there is `finished`.
@MainActor
class AppCase: XCTestCase {
    let app = XCUIApplication()
    private(set) var folder: URL!
    var library: URL { folder.appending(path: "Library") }
    var goOn: URL { folder.appending(path: "go-on") }
    var autoframeGoOn: URL { folder.appending(path: "autoframe-go-on") }

    override func setUp() async throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Should a test be async all the same, at least nothing here waits, taps or takes pictures after a failure: they would
    /// show another screen than their name says.
    var hasFailed: Bool { (testRun?.totalFailureCount ?? 0) > 0 }

    /// At the moment of the first failure, before anything else can happen on screen. Warnings of Xcode come here as well.
    override func record(_ issue: XCTIssue) {
        if issue.isFailure, Thread.isMainThread {
            nonisolated(unsafe) let test = self
            MainActor.assumeIsolated { test.attachFailure() }
        }
        super.record(issue)
    }

    private var isFailureAttached = false

    private func attachFailure() {
        guard !isFailureAttached else { return }
        isFailureAttached = true
        attach("fehler-\(name)")
    }

    override func tearDown() async throws {
        // Only if the failure came from another thread, where no picture can be taken.
        if hasFailed { attachFailure() }
        app.terminate()
        try? FileManager.default.removeItem(at: folder)
    }

    enum Look: String, CaseIterable { case dark, light, small, large }

    /// - Parameter file: what "Aus Dateien wählen" picks.
    /// - Parameter stall: what goes wrong or takes long, see `TestHooks`.
    /// - Parameter hold: frames after which the search stands still until it is cancelled or `goOn` exists.
    /// - Parameter breakSearch: frames after which the video cannot be read, once. With the stall "searching" iOS takes the
    ///   decoder away there every time, until `goOn` exists.
    /// - Parameter brake: the search waits while something is played.
    /// - Parameter holdExport: the same for the export.
    /// - Parameter holdSaving: Photos gets the film only when there is a file here.
    /// - Parameter holdAutoframe: Shots after which Autoframe stands still until it is cancelled or `autoframeGoOn` exists.
    /// - Parameter tutorial: comes by itself, as outside of a test. Otherwise the app begins with the first screen.
    /// - Parameter still: the cards of the tutorial do not move.
    /// - Parameter width: of the screen, in points. Otherwise the look decides.
    /// - Parameter height: of a screen with a width, without the bar with the time.
    func launch(
        file: URL? = nil, stall: String? = nil, hold: Int? = nil, breakSearch: Int? = nil, brake: Bool = false, holdExport: Int? = nil,
        holdSaving: URL? = nil, holdAutoframe: Int? = nil, tutorial: Bool = false, still: Bool = false, look: Look = .dark, width: Int? = nil,
        height: Int? = nil
    ) {
        guard !hasFailed else { return }
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["REFRAME_LIBRARY": library.path(percentEncoded: false)]
        app.launchEnvironment["REFRAME_FILE"] = file?.path(percentEncoded: false)
        app.launchEnvironment["REFRAME_STALL"] = stall
        app.launchEnvironment["REFRAME_HOLD"] = hold.map(String.init)
        app.launchEnvironment["REFRAME_GO_ON"] = goOn.path(percentEncoded: false)
        app.launchEnvironment["REFRAME_BREAK"] = breakSearch.map(String.init)
        app.launchEnvironment["REFRAME_BRAKE"] = brake ? "1" : nil
        app.launchEnvironment["REFRAME_HOLD_EXPORT"] = holdExport.map(String.init)
        app.launchEnvironment["REFRAME_HOLD_SAVING"] = holdSaving?.path(percentEncoded: false)
        app.launchEnvironment["REFRAME_HOLD_AUTOFRAME"] = holdAutoframe.map(String.init)
        app.launchEnvironment["REFRAME_AUTOFRAME_GO_ON"] = autoframeGoOn.path(percentEncoded: false)
        app.launchEnvironment["REFRAME_TUTORIAL"] = tutorial ? "1" : nil
        app.launchEnvironment["REFRAME_STILL"] = still ? "1" : nil
        app.launchEnvironment["REFRAME_SMALL"] = (width ?? (look == .small ? 375 : nil)).map(String.init)
        app.launchEnvironment["REFRAME_HEIGHT"] = height.map(String.init)
        if look == .large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }
        app.launchEnvironment["REFRAME_LOOK"] = look == .light ? "light" : "dark"
        app.launch()
    }

    func video(_ video: TestVideo, named name: String = "Test.mov") throws -> URL {
        let url = folder.appending(path: name)
        try finished { try await video.write(to: url) }
        return url
    }

    /// Waits for async work, so that the test itself need not be async.
    func finished<Value: Sendable>(_ work: @escaping @Sendable () async throws -> Value) throws -> Value {
        let result = OSAllocatedUnfairLock<Result<Value, any Error>?>(initialState: nil)
        let done = expectation(description: "async work")
        Task.detached {
            do {
                let value = try await work()
                result.withLock { $0 = .success(value) }
            } catch {
                result.withLock { $0 = .failure(error) }
            }
            done.fulfill()
        }
        wait(for: [done], timeout: 600)
        return try XCTUnwrap(result.withLock { $0 }).get()
    }

    func text(_ text: String, timeout: TimeInterval = 30, line: UInt = #line) {
        guard !hasFailed else { return }
        XCTAssert(app.staticTexts[text].waitForExistence(timeout: timeout), "no “\(text)”", line: line)
    }

    func tap(_ button: String, timeout: TimeInterval = 20, line: UInt = #line) {
        guard !hasFailed else { return }
        let name = button, button = app.buttons[name].firstMatch
        XCTAssert(button.waitForExistence(timeout: timeout), "no “\(name)”", line: line)
        button.tap()
    }

    /// For the first video of a test. In a fresh simulator on a slow runner more than a minute went by until it was read, or
    /// until its first piece was ready, and then the app went on by itself.
    static let firstVideo: TimeInterval = 180

    /// Imports the video of `launch` and takes the whole of it. The search begins.
    func importVideo(line: UInt = #line) {
        tap("Aus Dateien wählen", line: line)
        tap("Weiter", timeout: Self.firstVideo, line: line)
        let other = app.buttons["Anderes Video"].firstMatch
        if !hasFailed, !other.waitForNonExistence(timeout: 5) {
            lost("weiter")
            if other.exists { tap("Weiter", line: line) }
        }
    }

    /// Not just the first button of the list: with very large text the way to the tutorial is in it too, above the videos.
    var firstCard: XCUIElement { app.cells.buttons.matching(identifier: "video").firstMatch }

    /// The video at the top of the Library.
    func openFirstProject(line: UInt = #line) {
        guard !hasFailed else { return }
        let card = firstCard
        XCTAssert(card.waitForExistence(timeout: 20), "no video in the Library", line: line)
        card.tap()
    }

    /// Whether the condition holds before the time is up. That is no failure.
    func happens(within timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date.now + timeout
        while !condition() {
            if Date.now > end { return false }
            RunLoop.current.run(until: .now + 0.2)
        }
        return true
    }

    /// Waits until the condition holds.
    func wait(_ what: String, timeout: TimeInterval = 60, line: UInt = #line, until condition: () -> Bool) {
        guard !hasFailed else { return }
        if !happens(within: timeout, condition) { XCTFail("\(what) did not happen", line: line) }
    }

    /// The first piece is there, so the editor has opened by itself. From there to the overview once the search is over.
    func overview(_ count: Int, line: UInt = #line) {
        tap("Alle Shots", timeout: Self.firstVideo, line: line)
        // Right after the app is back on screen the simulator may lose a tap. The picture tells when that happened.
        let button = app.buttons["Alle Shots"].firstMatch
        if !hasFailed, !button.waitForNonExistence(timeout: 5) {
            lost("tipp")
            if button.exists { button.tap() }
        }
        ready(count, timeout: 180, line: line)
    }

    /// The overview, with every Shot there is. Those further down may not be on screen.
    func ready(_ count: Int, timeout: TimeInterval = 30, line: UInt = #line) {
        wait("\(count) Shots", timeout: timeout, line: line) { app.buttons["Autoframe, Setzt ihn für dich in allen Shots"].exists && (try? starts.count) == count }
    }

    /// The overview, whether the search is over or not.
    func inOverview(line: UInt = #line) {
        guard !hasFailed else { return }
        XCTAssert(app.buttons["Ähnliche"].waitForExistence(timeout: 30), "no overview", line: line)
    }

    /// Whether more Shots may come, by the tile behind the last one. In the overview it may be out of sight.
    var searchTile: XCUIElement { app.descendants(matching: .any)["search"].firstMatch }

    /// Something with these words, also as a part of what VoiceOver reads.
    func words(_ words: String, timeout: TimeInterval = 30, line: UInt = #line) {
        guard !hasFailed else { return }
        let element = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
        XCTAssert(element.waitForExistence(timeout: timeout), "no “\(words)”", line: line)
    }

    func picture(_ name: String) { if !hasFailed { attach(name) } }

    /// The simulator sometimes loses a touch (#41), and the test repeats it. The picture says which one, and CI warns. If the
    /// simulator did not break it off (`touches.log`), or it is always the same touch, the app is probably at fault.
    func lost(_ touch: String) {
        guard !hasFailed else { return }
        lostTouches += 1
        attach("verloren-\(touch)-\(lostTouches)-\(name)")
    }

    private var lostTouches = 0

    /// Xcode's audit sometimes does not come to its end on a slow runner. That is not about the app, which draws nothing while
    /// nobody touches it. Only then the audit is repeated, once, and it shows like a lost touch.
    func audit(ignoring isFine: ((XCUIAccessibilityAuditIssue) throws -> Bool)? = nil) throws {
        guard !hasFailed else { return }
        let types: XCUIAccessibilityAuditType = [.sufficientElementDescription, .hitRegion, .trait]
        // The runner gives up, or the audit itself.
        let ends = ["Timed out while running accessibility audit", "Audit failed to complete in time"]
        do { try app.performAccessibilityAudit(for: types, isFine) } catch where ends.contains(where: error.localizedDescription.contains) {
            lost("pruefung")
            try app.performAccessibilityAudit(for: types, isFine)
        }
    }

    /// Of the whole screen: the app may not be running any more, and asking it then never ends.
    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The folders of Projects, finished or not.
    var folders: [URL] { (try? FileManager.default.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)) ?? [] }

    /// Of the first Project that is complete.
    var projectFolder: URL? { folders.first { UUID(uuidString: $0.lastPathComponent) != nil } }

    /// The state of a Project as it is on the disk.
    func project() throws -> [String: Any] {
        let folder = try XCTUnwrap(projectFolder)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: "project.json"))) as? [String: Any])
    }

    /// Without what the search has not reached yet.
    var shots: [[String: Any]] {
        get throws { try XCTUnwrap(project()["shots"] as? [[String: Any]]).filter { $0["unsearched"] as? Bool != true } }
    }

    var starts: [Int] {
        get throws { try shots.compactMap { $0["start"] as? Int } }
    }

    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
}
