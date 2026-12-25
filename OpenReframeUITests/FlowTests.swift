// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// From picking a video to its Shots, with everything that can come in between.
final class FlowTests: EditorCase {
    /// Waits for so many finished pieces of the Proxy, at 300 frames each. The search has to stand still behind them.
    private func pieces(_ count: Int, line: UInt = #line) {
        wait("\(count) pieces", timeout: 180, line: line) { projectFolder.map { exists($0.appending(path: String(format: "proxy/%04d.json", count - 1))) } ?? false }
        XCTAssert(searchTile.waitForExistence(timeout: 30), "no search in the editor", line: line)
    }

    /// The screen before the editor, as long as there is not one finished piece.
    private func preparing(line: UInt = #line) { text("Gleich kannst du loslegen", line: line) }

    /// On the disk a slash in a name is a colon.
    func testFromAFileToItsShotsAndBack() async throws {
        let name = "Hochzeit \"A:B\" 🎬.mov"
        let file = try await video(TestVideo(scenes: [90, 70, 110, 60, 80]), named: name)
        launch(file: file)
        importVideo()
        overview(5)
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
                importVideo()
                overview(5)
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
        importVideo()
        pieces(5)
        // The eighth goes on in the next piece.
        words("von bisher 8")
        tap("Shot 2")
        drag(-120)
        saved("the drag") { $0[1].cx > 0.55 }
        let placed = try placed[1]
        app.terminate()

        let proxy = try XCTUnwrap(projectFolder).appending(path: "proxy")
        XCTAssertFalse(exists(proxy.appending(path: "0005.json")))
        let first = proxy.appending(path: "0000.mov").path(percentEncoded: false)
        let written = try FileManager.default.attributesOfItem(atPath: first)[.modificationDate] as? Date
        XCTAssertNotNil(written)
        // It opens in the editor and goes on searching.
        launch(hold: 1600)
        app.cells.buttons.firstMatch.tap()
        words("von bisher 8")
        XCTAssert(searchTile.exists)
        app.terminate()
        launch()
        app.cells.buttons.firstMatch.tap()
        overview(18)
        XCTAssertEqual(try starts, (0 ..< 18).map { $0 * 200 })
        XCTAssertEqual(try self.placed[1], placed)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: first)[.modificationDate] as? Date, written)
    }

    func testInTheBackgroundDuringTheSearch() async throws {
        let file = try await video(TestVideo(scenes: Self.scenes))
        // Not even with a search that waits for the player.
        launch(file: file, hold: 700, brake: true)
        importVideo()
        pieces(2)
        tap("Abspielen")
        XCTAssert(app.buttons["Pause"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        overview(18)
        XCTAssertEqual(try starts, (0 ..< 18).map { $0 * 200 })
        XCTAssertEqual(try project()["state"] as? String, "ready")
    }

    func testCancelledSearchGoesOnLater() async throws {
        let file = try await video(TestVideo(scenes: Self.scenes))
        launch(file: file, hold: 100)
        importVideo()
        preparing()
        tap("Abbrechen")
        text("Alles oder nur ein Teil?")
        tap("Anderes Video")
        text("Deine Videos")

        // The second tap must not start a search behind the one that is seen: nobody could cancel it.
        launch(stall: "opening", hold: 100)
        text("Deine Videos")
        let card = app.cells.buttons.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        card.tap()
        card.tap()
        preparing()
        sleep(8)
        tap("Abbrechen")
        tap("Anderes Video")
        text("Deine Videos")
        app.cells.buttons.firstMatch.tap()
        overview(18)
    }

    /// There iOS takes the decoder away, so nothing may start.
    func testImportEndsInTheBackground() async throws {
        let file = try await video(TestVideo(scenes: [90, 70]))
        launch(file: file, stall: "imported", hold: 100)
        tap("Aus Dateien wählen")
        wait("the copy") { projectFolder != nil }
        XCUIDevice.shared.press(.home)
        sleep(9)
        app.activate()
        XCTAssert(app.buttons["Teil abspielen"].waitForExistence(timeout: 30), "the video was not opened again")
        tap("Weiter")
        preparing()
        app.terminate()

        // A search that is not over, opened there.
        launch(stall: "opening")
        openFirstProject()
        XCUIDevice.shared.press(.home)
        sleep(9)
        XCTAssertFalse(exists(try XCTUnwrap(projectFolder).appending(path: "proxy/0000.json")))
        app.activate()
        overview(2)
    }

    /// The whole of a short video is picked, and any part of it can be, also after the search was broken off.
    func testPartOfAShortVideo() async throws {
        launch(file: try await video(TestVideo(scenes: [90, 70, 110, 60, 80])), hold: 100)
        tap("Aus Dateien wählen")
        text("Alles oder nur ein Teil?")
        text("Dein Video dauert 0:16 Minuten. Zieh an den Enden, wenn du nicht alles brauchst.")
        text("Ausgewählt: das ganze Video")
        XCTAssertFalse(app.buttons["Ganzes Video"].exists)
        XCTAssertEqual(try project()["state"] as? String, "waitingForRange")
        tap("Anfang eine Sekunde später")
        text("Ausgewählt: 0:15 Minuten")
        tap("Weiter")
        preparing()
        tap("Abbrechen")
        text("Ausgewählt: 0:15 Minuten")
        tap("Ende eine Sekunde früher")
        tap("Weiter")
        overview(5)
        XCTAssertEqual(try starts, [25, 90, 160, 270, 330])
        XCTAssertEqual(try shots.last?["end"] as? Int, 385)

        // Never asked again.
        app.terminate()
        launch()
        openFirstProject()
        text("5 Shots")
    }

    /// There is no part of it, but it goes the same way.
    func testVideoOfOnePicture() async throws {
        launch(file: try await video(TestVideo(scenes: [1])))
        tap("Aus Dateien wählen")
        text("Dein Video dauert höchstens eine Sekunde. Kürzer geht es nicht.")
        XCTAssert(app.buttons["Teil abspielen"].waitForExistence(timeout: 30))
        sleep(1)
        picture("teil-ein-bild")
        tap("Teil abspielen")
        tap("Ende eine Sekunde früher")
        text("Ausgewählt: das ganze Video")
        tap("Weiter")
        XCTAssert(picture.waitForExistence(timeout: 60), "the editor did not open")
        wait("the end of the search") { (try? project()["state"] as? String) == "ready" }
        XCTAssertEqual(try shots.map { $0["end"] as? Int }, [1])
    }

    /// Pictures that could not be made in the background.
    func testMissingPicturesAreMadeAfterwards() async throws {
        let file = try await video(TestVideo(scenes: [90, 70, 80]))
        launch(file: file)
        importVideo()
        overview(3)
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
        overview(3)
    }

    /// For a moment, while the app is on screen. The video is fine, so it is opened once more.
    func testTheDecoderIsAwayWhileALongVideoIsOpened() async throws {
        launch(file: try await video(Self.long), stall: "reopening")
        tap("Aus Dateien wählen")
        XCTAssert(app.buttons["Teil abspielen"].waitForExistence(timeout: 30), "the video was not opened again")
        text("Welchen Teil brauchst du?")
        XCTAssertEqual(try project()["state"] as? String, "waitingForRange")
    }

    /// The search opens the video itself, so it stays on screen when the opening for the screen before it is broken off.
    func testSearchStartsWhileALongVideoIsOpened() async throws {
        try await pickBeforeTheVideoIsOpen(hold: 100)
        tap("Verarbeitung starten")
        sleep(5)
        preparing()
        XCTAssertEqual(try project()["state"] as? String, "searchingForCuts")
        tap("Abbrechen")
        text("Welchen Teil brauchst du?")
        text("Ausgewählt: 1:00 Minuten")
        tap("Verarbeitung starten")
        overview(3)
        XCTAssertEqual(try project()["state"] as? String, "ready")
    }

    func testPartOfALongVideo() async throws {
        let file = try await video(Self.long)
        launch(file: file, hold: 400)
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
        tap("Anfang eine Sekunde später")
        tap("Verarbeitung starten")
        // The video begins before its Shots, also as long as they are searched.
        tap("Shot 3", timeout: 60)
        drag(-120)
        saved("the drag") { $0[2].cx > 0.55 }
        let placed = try placed[2]
        try Data().write(to: goOn)
        overview(30)
        XCTAssertEqual(try starts, [5] + (1 ..< 30).map { $0 * 100 })
        XCTAssertEqual(try shots.last?["end"] as? Int, 2985)
        XCTAssertEqual(try self.placed[2], placed)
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
        tap("Weiter", timeout: 120)
        tap("Alle Shots", timeout: 180)
        text("Der Ausschnitt sitzt überall in der Mitte. Tippe auf einen Shot, wenn er dort woanders hin soll.", timeout: 180)
        XCTAssertEqual(try project()["state"] as? String, "ready")
        picture("fotos-uebersicht")
    }
}
