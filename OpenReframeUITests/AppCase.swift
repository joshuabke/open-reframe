// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// Starts the app with a Library of its own and lays the screens down as pictures, for a look next to the mockups.
@MainActor
class AppCase: XCTestCase {
    let app = XCUIApplication()
    private(set) var folder: URL!
    var library: URL { folder.appending(path: "Library") }
    var goOn: URL { folder.appending(path: "go-on") }

    override func setUp() async throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// XCTest does not stop an async test after a failure. So nothing here waits, taps or takes pictures any more: they
    /// would show another screen than their name says.
    private var hasFailed: Bool { (testRun?.totalFailureCount ?? 0) > 0 }

    override func tearDown() async throws {
        if hasFailed { attach("fehler-\(name)") }
        app.terminate()
        try? FileManager.default.removeItem(at: folder)
    }

    enum Look: String, CaseIterable { case dark, light, small, large }

    /// - Parameter file: what "Aus Dateien wählen" picks.
    /// - Parameter stall: what goes wrong or takes long, see `TestHooks`.
    /// - Parameter hold: frames after which the search stands still until it is cancelled.
    /// - Parameter holdExport: the same for the export.
    /// - Parameter holdSaving: Photos gets the film only when there is a file here.
    /// - Parameter holdAutoframe: Shots after which Autoframe stands still until it is cancelled or `goOn` exists.
    func launch(file: URL? = nil, stall: String? = nil, hold: Int? = nil, holdExport: Int? = nil, holdSaving: URL? = nil, holdAutoframe: Int? = nil, look: Look = .dark) {
        guard !hasFailed else { return }
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["REFRAME_LIBRARY": library.path(percentEncoded: false)]
        app.launchEnvironment["REFRAME_FILE"] = file?.path(percentEncoded: false)
        app.launchEnvironment["REFRAME_STALL"] = stall
        app.launchEnvironment["REFRAME_HOLD"] = hold.map(String.init)
        app.launchEnvironment["REFRAME_HOLD_EXPORT"] = holdExport.map(String.init)
        app.launchEnvironment["REFRAME_HOLD_SAVING"] = holdSaving?.path(percentEncoded: false)
        app.launchEnvironment["REFRAME_HOLD_AUTOFRAME"] = holdAutoframe.map(String.init)
        app.launchEnvironment["REFRAME_GO_ON"] = goOn.path(percentEncoded: false)
        app.launchEnvironment["REFRAME_SMALL"] = look == .small ? "1" : nil
        if look == .large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }
        app.launchEnvironment["REFRAME_LOOK"] = look == .light ? "light" : "dark"
        app.launch()
    }

    func video(_ video: TestVideo, named name: String = "Test.mov") async throws -> URL {
        let url = folder.appending(path: name)
        try await video.write(to: url)
        return url
    }

    func text(_ text: String, timeout: TimeInterval = 30, line: UInt = #line) {
        guard !hasFailed else { return }
        XCTAssert(app.staticTexts[text].waitForExistence(timeout: timeout), "no “\(text)”", line: line)
    }

    func tap(_ button: String, line: UInt = #line) {
        guard !hasFailed else { return }
        let button = app.buttons[button].firstMatch
        XCTAssert(button.waitForExistence(timeout: 20), line: line)
        button.tap()
    }

    /// Waits until the condition holds.
    func wait(_ what: String, timeout: TimeInterval = 60, line: UInt = #line, until condition: () -> Bool) {
        guard !hasFailed else { return }
        let end = Date.now + timeout
        while !condition() {
            if Date.now > end { return XCTFail("\(what) did not happen", line: line) }
            RunLoop.current.run(until: .now + 0.2)
        }
    }

    func picture(_ name: String) { if !hasFailed { attach(name) } }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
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

    var shots: [[String: Any]] {
        get throws { try XCTUnwrap(project()["shots"] as? [[String: Any]]) }
    }

    var starts: [Int] {
        get throws { try shots.compactMap { $0["start"] as? Int } }
    }

    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
}
