// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// Starts the app with a Library of its own and lays the screens down as pictures, for a look next to the mockups.
@MainActor
class AppCase: XCTestCase {
    let app = XCUIApplication()
    private(set) var folder: URL!
    var library: URL { folder.appending(path: "Library") }

    override func setUp() async throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDown() async throws {
        app.terminate()
        try? FileManager.default.removeItem(at: folder)
    }

    enum Look: String, CaseIterable { case dark, light, small, large }

    /// - Parameter file: what "Aus Dateien wählen" picks.
    func launch(file: URL? = nil, stall: String? = nil, look: Look = .dark) {
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        app.launchEnvironment = ["REFRAME_LIBRARY": library.path(percentEncoded: false)]
        app.launchEnvironment["REFRAME_FILE"] = file?.path(percentEncoded: false)
        app.launchEnvironment["REFRAME_STALL"] = stall
        app.launchEnvironment["REFRAME_SMALL"] = look == .small ? "1" : nil
        if look == .large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"] }
        XCUIDevice.shared.appearance = look == .light ? .light : .dark
        app.launch()
    }

    func video(_ video: TestVideo, named name: String = "Test.mov") async throws -> URL {
        let url = folder.appending(path: name)
        try await video.write(to: url)
        return url
    }

    func text(_ text: String, timeout: TimeInterval = 30, line: UInt = #line) {
        XCTAssert(app.staticTexts[text].waitForExistence(timeout: timeout), "no “\(text)”", line: line)
    }

    func tap(_ button: String, line: UInt = #line) {
        let button = app.buttons[button].firstMatch
        XCTAssert(button.waitForExistence(timeout: 20), line: line)
        button.tap()
    }

    /// Waits until the condition holds.
    func wait(_ what: String, timeout: TimeInterval = 60, line: UInt = #line, until condition: () -> Bool) {
        let end = Date.now + timeout
        while !condition() {
            if Date.now > end { return XCTFail("\(what) did not happen", line: line) }
            RunLoop.current.run(until: .now + 0.2)
        }
    }

    func picture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// The folders of Projects, finished or not.
    var folders: [URL] { (try? FileManager.default.contentsOfDirectory(at: library, includingPropertiesForKeys: nil)) ?? [] }
}
