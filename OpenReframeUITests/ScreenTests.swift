// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// Every screen of the import, in dark and light, on the smallest iPhone and with large text.
final class ScreenTests: AppCase {
    func testStart() {
        for look in Look.allCases {
            launch(look: look)
            text("Dein Video in einem anderen Format")
            picture("start-\(look)")
        }
    }

    func testLoading() {
        for look in Look.allCases {
            launch(file: folder.appending(path: "Grachtenfilm_final.mov"), stall: "iCloud", look: look)
            tap("Aus Dateien wählen")
            text("Video wird geladen")
            picture("laden-\(look)")
            tap("Abbrechen")
            text("Dein Video in einem anderen Format")
            XCTAssertEqual(folders, [])
        }
    }

    func testProblems() throws {
        let file = folder.appending(path: "Kamera_B_raw.mov")
        try Data("no video".utf8).write(to: file)
        for look in Look.allCases {
            launch(file: file, look: look)
            tap("Aus Dateien wählen")
            XCTAssert(app.buttons["Anderes Video auswählen"].waitForExistence(timeout: 20))
            picture("format-fehler-\(look)")
        }
        launch(file: file, stall: "offline")
        tap("Aus Dateien wählen")
        text("Keine Verbindung")
        picture("keine-verbindung")
        launch(file: file, stall: "full")
        tap("Aus Dateien wählen")
        text("Dein iPhone ist voll")
        picture("voll")
        launch(file: file, stall: "fullLoading")
        tap("Aus Dateien wählen")
        text("Dein iPhone ist voll")
        tap("Zurück")
        text("Dein Video in einem anderen Format")
        XCTAssertEqual(folders, [])
    }

    func testOwnRatio() {
        launch()
        tap("Frei")
        app.textFields["Breite"].typeText("21")
        app.textFields["Höhe"].tap()
        app.textFields["Höhe"].typeText("9")
        picture("eigenes-format")
        tap("Übernehmen")
        XCTAssert(app.buttons["Eigenes Format, 21:9"].waitForExistence(timeout: 10))
        XCTAssert(app.buttons["Eigenes Format, 21:9"].isSelected)
    }

    func testLongVideo() async throws {
        // Ten minutes in few pictures.
        let file = try await video(
            TestVideo(rate: 5, scenes: Array(repeating: 100, count: 30), size: CGSize(width: 320, height: 180)), named: "Grachtenfilm_final.mov"
        )
        for look in Look.allCases {
            launch(file: file, look: look)
            if folders.isEmpty { tap("Aus Dateien wählen") } else { app.cells.buttons.firstMatch.tap() }
            text("Welchen Teil brauchst du?")
            XCTAssert(app.buttons["Teil abspielen"].waitForExistence(timeout: 20))
            sleep(2)
            picture("teil-\(look)")
            tap("Anderes Video")
            text("Deine Videos")
        }
    }

    /// As long as the one in the mockup, and it can start before the video is open.
    func testShortVideo() async throws {
        let file = try await video(TestVideo(scenes: Array(repeating: 140, count: 15)), named: "Grachtenfilm_final.mov")
        for look in Look.allCases {
            launch(file: file, look: look)
            if folders.isEmpty { tap("Aus Dateien wählen") } else { app.cells.buttons.firstMatch.tap() }
            text("Alles oder nur ein Teil?")
            XCTAssert(app.buttons["Teil abspielen"].waitForExistence(timeout: 20))
            sleep(2)
            picture("teil-kurz-\(look)")
            tap("Anderes Video")
            text("Deine Videos")
        }
        launch(stall: "video", hold: 100)
        app.cells.buttons.firstMatch.tap()
        text("Ausgewählt: das ganze Video")
        picture("teil-kurz-noch-nicht-offen")
        XCTAssertFalse(app.buttons["Teil abspielen"].exists)
        tap("Weiter")
        text("Gleich kannst du loslegen")
    }

    func testAccessibility() async throws {
        let file = try await video(TestVideo(scenes: [60, 60]))
        launch(file: file)
        text("Dein Video in einem anderen Format")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait])
        tap("Aus Dateien wählen")
        XCTAssert(app.buttons["Teil abspielen"].waitForExistence(timeout: 20))
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait])
        tap("Weiter")
        overview(2)
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait])
        XCTAssert(app.descendants(matching: .any)["Shot 2"].exists)
        tap("Zurück")
        text("Deine Videos")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait])
    }
}
