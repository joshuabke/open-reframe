// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

@MainActor
final class ScreenTests: XCTestCase {
    func testStarts() {
        let app = XCUIApplication()
        app.launch()
        XCTAssert(app.staticTexts["Dein Video in einem anderen Format"].waitForExistence(timeout: 20))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        shot.name = "start"
        add(shot)
    }
}
