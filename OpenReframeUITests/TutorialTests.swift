// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// Every other test begins without the tutorial, see `AppCase.launch`. The cards stand still here, except in the last pictures.
final class TutorialTests: AppCase {
    private static let help = "So geht’s, Tutorial öffnen"

    private func card(_ number: Int, line: UInt = #line) {
        guard !hasFailed else { return }
        let dots = app.descendants(matching: .any)["Folie \(number) von 6"].firstMatch
        XCTAssert(dots.waitForExistence(timeout: 20), "no card \(number)", line: line)
    }

    func testFirstStartToTheEnd() throws {
        launch(tutorial: true, still: true)
        for number in 1 ... 5 {
            card(number)
            XCTAssert(app.buttons["Überspringen"].isHittable)
            try audit()
            tap("Weiter")
        }
        card(6)
        try audit()
        tap("Los geht’s")
        text("Lade ein Video")
        app.terminate()
        launch(tutorial: true, still: true)
        text("Lade ein Video")
        XCTAssertFalse(app.buttons["Überspringen"].exists)
    }

    func testSkippedAndOpenedAgain() {
        launch(tutorial: true, still: true)
        card(1)
        tap("Weiter")
        card(2)
        tap("Überspringen")
        text("Lade ein Video")
        app.terminate()
        launch(tutorial: true, still: true)
        text("Lade ein Video")
        // Always from the beginning, and with a finger to both sides.
        tap(Self.help)
        card(1)
        app.swipeLeft()
        card(2)
        app.swipeRight()
        card(1)
    }

    /// Who used the app before there was a tutorial.
    func testNotWithVideos() throws {
        launch(file: try video(TestVideo(scenes: [60, 60])))
        importVideo()
        overview(2)
        app.terminate()
        launch(tutorial: true, still: true)
        text("Deine Videos")
        XCTAssertFalse(app.buttons["Überspringen"].exists)
        XCTAssertFalse(app.cells.buttons[Self.help].exists)
        picture("tutorial-start-wieder")
        tap(Self.help)
        card(1)
        tap("Überspringen")
        text("Deine Videos")
        // Very large text needs the room, so the way to the tutorial scrolls with the videos.
        launch(tutorial: true, still: true, look: .large)
        XCTAssert(app.cells.buttons[Self.help].waitForExistence(timeout: 20))
        picture("tutorial-start-wieder-large")
        openFirstProject()
        inOverview()
    }

    /// Every card as it is with "Reduce Motion", and once as they move.
    func testCards() {
        for look in Look.allCases {
            launch(still: true, look: look)
            cards("\(look)")
        }
        launch(still: true, width: 320, height: 548)
        cards("schmal")
        launch()
        cards("bewegt")
    }

    private func cards(_ name: String) {
        tap(Self.help)
        for number in 1 ... 6 {
            card(number)
            // It has come to rest.
            RunLoop.current.run(until: .now + 1)
            XCTAssert(app.buttons["Überspringen"].isHittable, "no way out of card \(number), \(name)")
            XCTAssert(app.buttons[number == 6 ? "Los geht’s" : "Weiter"].isHittable, "no way on from card \(number), \(name)")
            picture("tutorial-\(number)-\(name)")
            tap(number == 6 ? "Los geht’s" : "Weiter")
        }
        text("Lade ein Video")
    }
}
