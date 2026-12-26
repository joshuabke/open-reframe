// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// The interface of another app over the picture. It cannot be found in the app, because it must not be there for
/// VoiceOver, so the pictures show what it looks like, and the tests what it does.
final class OverlayTests: EditorCase {
    private let apps = ["TikTok", "Instagram Reels", "Facebook Reels", "YouTube Shorts"]
    private var button: XCUIElement { app.buttons["overlay"].firstMatch }
    private var counts: URL { folder.appending(path: "counts.json") }

    private func drawings() -> Int {
        (try? JSONDecoder().decode([String: Int].self, from: Data(contentsOf: counts)))?["overlays"] ?? 0
    }

    private func choose(_ name: String, line: UInt = #line) {
        guard !hasFailed else { return }
        XCTAssert(button.waitForExistence(timeout: 20), line: line)
        button.tap()
        tap(name, line: line)
        wait("the choice of \(name)", timeout: 10, line: line) { button.value as? String == name && !app.buttons["Aus"].exists }
    }

    private func openShot(_ number: Int, line: UInt = #line) {
        tap("Shot \(number)", line: line)
        guard !hasFailed else { return }
        XCTAssert(picture.waitForExistence(timeout: 20), line: line)
    }

    func testStaysWhereItIsWanted() throws {
        launch(file: try video(TestVideo(scenes: [90, 200])))
        importVideo()
        overview(2)
        app.terminate()
        app.launchEnvironment["REFRAME_COUNTS"] = counts.path(percentEncoded: false)
        app.launch()
        openFirstProject()
        openShot(1)
        XCTAssertEqual(button.value as? String, "Aus")
        XCTAssertEqual(drawings(), 0)

        // How far a finger moves the Crop depends on the size of the picture.
        drag(-60)
        saved("a drag without") { $0[0].cx > 0.52 }
        let without = try placed[0].cx - 0.5
        tap("Rückgängig")
        saved("undo") { $0[0].cx == 0.5 }

        let project = try Data(contentsOf: XCTUnwrap(projectFolder).appending(path: "project.json"))
        // A tap somewhere else closes the choice, and does nothing but that.
        let elsewhere = app.buttons["Shot 2"].frame
        button.tap()
        XCTAssert(app.buttons["TikTok"].waitForExistence(timeout: 10))
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: elsewhere.midX, dy: elsewhere.midY)).tap()
        XCTAssert(app.buttons["TikTok"].waitForNonExistence(timeout: 5))
        XCTAssert(app.buttons["Shot 1"].isSelected)
        XCTAssertEqual(button.value as? String, "Aus")

        choose("TikTok")
        wait("the drawing", timeout: 10) { drawings() == 1 }
        sleep(1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(projectFolder).appending(path: "project.json")), project)

        // The fingers reach the picture below, which is smaller now.
        drag(-60)
        saved("a drag below") { $0[0].cx > 0.52 }
        XCTAssertGreaterThan(try placed[0].cx - 0.5, without * 1.02)
        picture.pinch(withScale: 2, velocity: 2)
        saved("the zoom below") { $0[0].zoom > 1.3 }

        // Another Shot, and playing. It is not drawn again.
        openShot(2)
        XCTAssertEqual(button.value as? String, "TikTok")
        tap("Abspielen")
        sleep(3)
        XCTAssert(app.buttons["Pause"].exists)
        tap("Pause")
        XCTAssertEqual(drawings(), 1)

        // In the Whole View there is no film to compare with.
        tap("Ganzes Bild zeigen")
        XCTAssert(button.waitForNonExistence(timeout: 5))
        picture("ganzes-bild-ohne-oberflaeche")
        tap("Fertiges Bild zeigen")
        XCTAssert(button.waitForExistence(timeout: 5))
        XCTAssertEqual(button.value as? String, "TikTok")

        // At the next start of the app too, until it is switched off.
        app.terminate()
        app.launch()
        openFirstProject()
        openShot(1)
        XCTAssertEqual(button.value as? String, "TikTok")
        choose("Aus")
        app.terminate()
        app.launch()
        openFirstProject()
        openShot(1)
        XCTAssertEqual(button.value as? String, "Aus")
    }

    func testOnlyInPortrait() throws {
        launch(file: try video(TestVideo(scenes: [60, 60])))
        tap("1:1")
        importVideo()
        overview(2)
        openShot(2)
        XCTAssert(app.buttons["Ganzes Bild zeigen"].exists)
        XCTAssertFalse(button.exists)
    }

    /// Every app in dark, light, on the smallest iPhone and with large text, for a look next to the mockups.
    func testScreens() throws {
        let film = TestVideo(scenes: [60, 60], size: CGSize(width: 1920, height: 1080), pictures: [0: .film("w04"), 1: .film("w01")])
        launch(file: try video(film))
        importVideo()
        overview(2)
        for look in Look.allCases {
            launch(look: look)
            openFirstProject()
            openShot(1)
            let edge = button.frame.minX
            button.tap()
            XCTAssert(app.buttons["TikTok"].waitForExistence(timeout: 10))
            XCTAssert(app.buttons["Aus"].isSelected)
            sleep(1)
            for name in ["Aus"] + apps {
                let row = app.buttons[name].frame
                XCTAssert(row.minX >= 0 && row.maxX <= edge && row.width > 150, "\(name) at \(row)")
            }
            picture("vergleich-auswahl-\(look)")
            if look == .dark { try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) }
            tap("Aus")
            for name in apps {
                choose(name)
                sleep(1)
                picture("vergleich-\(name.split(separator: " ")[0].lowercased())-\(look)")
            }
            if look == .dark {
                try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait])
                pictureMeanwhile("vergleich-beim-ziehen") { hold(movedBy: -110) }
            }
            choose("Aus")
        }

        // The narrowest screen iOS knows, a small iPhone with larger content, and large text.
        launch(look: .large, width: 320)
        openFirstProject()
        openShot(1)
        let (left, right, bottom) = (picture.frame.minX, button.frame.minX, app.buttons["Ganzes Bild zeigen"].frame.maxY)
        button.tap()
        XCTAssert(app.buttons["TikTok"].waitForExistence(timeout: 10))
        for name in ["Aus"] + apps {
            let row = app.buttons[name].frame
            // All of them are there without scrolling.
            XCTAssert(row.minX >= left && row.maxX <= right && row.maxY <= bottom && row.width > 150, "\(name) at \(row)")
        }
        picture("vergleich-auswahl-320")
    }
}
