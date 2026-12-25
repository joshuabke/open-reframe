// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// From picking a video to its Shots, with everything that can come in between.
final class FlowTests: AppCase {
    /// Of the first Project that is complete.
    private var projectFolder: URL? { folders.first { UUID(uuidString: $0.lastPathComponent) != nil } }

    /// The state of a Project as it is on the disk.
    private func project() throws -> [String: Any] {
        let folder = try XCTUnwrap(projectFolder)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: "project.json"))) as? [String: Any])
    }

    private var starts: [Int] {
        get throws { try XCTUnwrap(project()["shots"] as? [[String: Any]]).compactMap { $0["start"] as? Int } }
    }

    /// Waits for so many finished pieces of the Proxy, at 300 frames each. The search has to stand still behind them.
    private func pieces(_ count: Int, line: UInt = #line) {
        wait("\(count) pieces", timeout: 180, line: line) { projectFolder.map { exists($0.appending(path: String(format: "proxy/%04d.json", count - 1))) } ?? false }
        searching(line: line)
    }

    private func searching(line: UInt = #line) { text("Schnitte werden gesucht", line: line) }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

    /// On the disk a slash in a name is a colon.
    func testFromAFileToItsShotsAndBack() async throws {
        let name = "Hochzeit \"A:B\" 🎬.mov"
        let file = try await video(TestVideo(scenes: [90, 70, 110, 60, 80]), named: name)
        launch(file: file)
        tap("Aus Dateien wählen")
        text("5 Shots")
        XCTAssertEqual(try starts, [0, 90, 160, 270, 330])

        // Nothing is asked for twice.
        app.terminate()
        launch(file: file)
        text("Deine Videos")
        picture("start-wieder-eins")
        app.cells.buttons.firstMatch.tap()
        text("5 Shots")
        tap("Zurück")

        for look in Look.allCases {
            launch(file: file, look: look)
            text("Deine Videos")
            // Two videos, as in the mockup.
            if look == .dark {
                tap("4:5")
                tap("Aus Dateien wählen")
                text("5 Shots")
                tap("Zurück")
                text("Deine Videos")
            }
            sleep(1)
            picture("start-wieder-\(look)")
            app.cells.buttons.firstMatch.tap()
            text("5 Shots")
            sleep(1)
            picture("uebersicht-\(look)")
        }

        launch(file: file)
        for left in [1, 0] {
            app.cells.buttons.firstMatch.swipeLeft()
            tap("Löschen")
            wait("deleting") { folders.count == left }
        }
        text("Dein Video in einem anderen Format")
        XCTAssert(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    /// Long enough to be interrupted: twelve pieces of the Proxy.
    private static let scenes = Array(repeating: 200, count: 18)

    func testClosedDuringTheSearch() async throws {
        let file = try await video(TestVideo(scenes: Self.scenes), named: "Grachtenfilm_final.mov")
        launch(file: file, hold: 1600)
        tap("Aus Dateien wählen")
        pieces(5)
        // The eighth goes on in the next piece, so it has a tile without a number and does not count yet.
        wait("the Shots of these pieces") { app.descendants(matching: .any)["progress"].firstMatch.label.contains("7 Shots gefunden") }
        XCTAssert(app.descendants(matching: .any)["Shot 7"].exists, "no Shot 7")
        XCTAssertFalse(app.descendants(matching: .any)["Shot 8"].exists, "the open Shot has a number")
        sleep(1)
        picture("suche-dark")
        searching()
        app.terminate()

        let proxy = try XCTUnwrap(projectFolder).appending(path: "proxy")
        XCTAssertFalse(exists(proxy.appending(path: "0005.json")))
        let first = proxy.appending(path: "0000.mov").path(percentEncoded: false)
        let written = try FileManager.default.attributesOfItem(atPath: first)[.modificationDate] as? Date
        XCTAssertNotNil(written)
        for look in [Look.light, .small, .large] {
            launch(hold: 1600, look: look)
            text("Deine Videos")
            app.cells.buttons.firstMatch.tap()
            searching()
            sleep(2)
            picture("suche-\(look)")
            searching()
        }
        launch()
        app.cells.buttons.firstMatch.tap()
        text("18 Shots", timeout: 180)
        XCTAssertEqual(try starts, (0 ..< 18).map { $0 * 200 })
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: first)[.modificationDate] as? Date, written)
    }

    func testInTheBackgroundDuringTheSearch() async throws {
        let file = try await video(TestVideo(scenes: Self.scenes))
        launch(file: file, hold: 700)
        tap("Aus Dateien wählen")
        pieces(2)
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        text("18 Shots", timeout: 180)
        XCTAssertEqual(try starts, (0 ..< 18).map { $0 * 200 })
        XCTAssertEqual(try project()["state"] as? String, "ready")
    }

    func testCancelledSearchGoesOnLater() async throws {
        let file = try await video(TestVideo(scenes: Self.scenes))
        launch(file: file, hold: 700)
        tap("Aus Dateien wählen")
        pieces(2)
        tap("Abbrechen")
        text("Deine Videos")

        // The second tap must not start a search behind the one that is seen: nobody could cancel it.
        launch(stall: "opening", hold: 700)
        text("Deine Videos")
        let card = app.cells.buttons.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        card.tap()
        card.tap()
        searching()
        sleep(5)
        tap("Abbrechen")
        text("Deine Videos")
        app.cells.buttons.firstMatch.tap()
        text("18 Shots", timeout: 180)
    }

    /// There iOS takes the decoder away, so nothing may start.
    func testImportEndsInTheBackground() async throws {
        let file = try await video(TestVideo(scenes: [90, 70]))
        launch(file: file, stall: "imported")
        tap("Aus Dateien wählen")
        wait("the copy") { projectFolder != nil }
        XCUIDevice.shared.press(.home)
        sleep(9)
        XCTAssertFalse(exists(try XCTUnwrap(projectFolder).appending(path: "proxy")))
        app.activate()
        text("2 Shots", timeout: 60)
    }

    /// Pictures that could not be made in the background.
    func testMissingPicturesAreMadeAfterwards() async throws {
        let file = try await video(TestVideo(scenes: [90, 70, 80]))
        launch(file: file)
        tap("Aus Dateien wählen")
        text("3 Shots")
        let thumbs = try XCTUnwrap(projectFolder).appending(path: "thumbs")
        let names = { Set((try? FileManager.default.contentsOfDirectory(atPath: thumbs.path(percentEncoded: false))) ?? []) }
        wait("the pictures") { names().count == 4 }
        let all = names()
        XCUIDevice.shared.press(.home)
        sleep(2)
        for name in all { try FileManager.default.removeItem(at: thumbs.appending(path: name)) }
        app.activate()
        wait("the pictures again", timeout: 20) { names() == all }
    }

    /// Ten minutes in few pictures.
    private static let long = TestVideo(rate: 5, scenes: Array(repeating: 100, count: 30), size: CGSize(width: 320, height: 180))

    /// A part can be picked before the video is open. Then nothing plays yet.
    private func pickBeforeTheVideoIsOpen(hold: Int? = nil) async throws {
        launch(file: try await video(Self.long), stall: "video", hold: hold)
        tap("Aus Dateien wählen")
        text("Welchen Teil brauchst du?")
        sleep(2)
        XCTAssertFalse(app.buttons["Teil abspielen"].exists)
    }

    /// Leaving the app breaks off the opening. That is no damage: it begins again.
    func testInTheBackgroundWhileALongVideoIsOpened() async throws {
        try await pickBeforeTheVideoIsOpen()
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssert(app.buttons["Teil abspielen"].waitForExistence(timeout: 30), "the video was not opened again")
        text("Welchen Teil brauchst du?")
        XCTAssertEqual(try project()["state"] as? String, "waitingForRange")
        tap("Verarbeitung starten")
        text("3 Shots", timeout: 60)
    }

    /// The search opens the video itself, so it stays on screen when the opening for the screen before it is broken off.
    func testSearchStartsWhileALongVideoIsOpened() async throws {
        try await pickBeforeTheVideoIsOpen(hold: 100)
        tap("Verarbeitung starten")
        sleep(5)
        searching()
        XCTAssertEqual(try project()["state"] as? String, "searchingForCuts")
        tap("Abbrechen")
        text("Welchen Teil brauchst du?")
        tap("Verarbeitung starten")
        text("3 Shots", timeout: 60)
        XCTAssertEqual(try project()["state"] as? String, "ready")
    }

    func testPartOfALongVideo() async throws {
        let file = try await video(Self.long)
        launch(file: file)
        tap("Aus Dateien wählen")
        text("Welchen Teil brauchst du?")
        text("Ausgewählt: 1:00 Minuten")
        XCTAssertEqual(try project()["state"] as? String, "waitingForRange")

        tap("Ende eine Sekunde später")
        text("Ausgewählt: 1:01 Minuten")
        tap("Anfang eine Sekunde später")
        text("Ausgewählt: 1:00 Minuten")
        let end = app.descendants(matching: .any)["endHandle"].firstMatch
        end.press(forDuration: 0.1, thenDragTo: app.buttons["Ende eine Sekunde später"])
        XCTAssertFalse(app.staticTexts["Ausgewählt: 1:00 Minuten"].exists)
        tap("Teil abspielen")
        XCTAssert(app.buttons["Pause"].waitForExistence(timeout: 10))
        tap("Pause")

        tap("Ganzes Video")
        text("Ausgewählt: 10:00 Minuten")
        for _ in 0 ..< 3 { tap("Ende eine Sekunde früher") }
        tap("Verarbeitung starten")
        text("30 Shots", timeout: 180)
        let shots = try XCTUnwrap(project()["shots"] as? [[String: Any]])
        XCTAssertEqual(shots.last?["end"] as? Int, 2985)
    }

    /// With the picker of the system. A video has to be in Photos before: `simctl addmedia`.
    func testFromPhotos() throws {
        launch(stall: "decoder")
        tap("Aus Fotos wählen")
        let videos = app.scrollViews.images.matching(NSPredicate(format: "label CONTAINS[c] 'Video'"))
        XCTAssert(videos.firstMatch.waitForExistence(timeout: 60), "no video in Photos")
        // The picker is another app, which does not say whether its pictures can be tapped.
        videos.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // iOS took the decoder away. The video is fine and need not be picked again.
        text("Das Video ließ sich nicht prüfen", timeout: 120)
        picture("nicht-geprueft")
        tap("Noch einmal versuchen")
        text("Der Ausschnitt sitzt überall in der Mitte.", timeout: 180)
        XCTAssertEqual(try project()["state"] as? String, "ready")
        picture("fotos-uebersicht")
    }
}
