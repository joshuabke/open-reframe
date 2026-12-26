// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import XCTest

/// From the Shots to the saved film, and what can come in between.
final class EditorTests: EditorCase {
    /// Imports a video and waits for its Shots.
    private func open(_ video: TestVideo, count: Int, stall: String? = nil, holdExport: Int? = nil, holdSaving: URL? = nil, look: Look = .dark, named name: String = "Test.mov") throws {
        let file = try self.video(video, named: name)
        launch(file: file, holdExport: holdExport, holdSaving: holdSaving, look: look)
        importVideo()
        overview(count)
    }

    func testFromTheShotsToTheSavedFilm() throws {
        try open(TestVideo(scenes: [90, 70, 110]), count: 3, named: "Hochzeit.mov")
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Rückgängig"].isEnabled)
        XCTAssertGreaterThan(picture.frame.height, app.frame.height * 0.6)
        XCTAssertGreaterThan(app.buttons["Export"].frame.width, 60)

        // One drag is one step, and only this Shot moves.
        drag(-120)
        saved("the drag") { $0[1].cx > 0.55 && $0[1].isChangedByHand && $0[0].cx == 0.5 && $0[2].cx == 0.5 }
        let cx = try placed[1].cx
        tap("Rückgängig")
        saved("undo") { $0[1] == Placed(cx: 0.5, zoom: 1, isChangedByHand: false) }
        XCTAssertFalse(app.buttons["Rückgängig"].isEnabled)
        tap("Wiederholen")
        saved("redo") { $0[1].cx == cx }

        picture.pinch(withScale: 2, velocity: 2)
        saved("the zoom") { $0[1].zoom > 1.3 }
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Zoom '")).firstMatch
        XCTAssert(chip.waitForExistence(timeout: 5))
        chip.tap()
        saved("the zoom back") { $0[1].zoom == 1 }
        XCTAssert(chip.waitForNonExistence(timeout: 5))
        picture.pinch(withScale: 2, velocity: 2)
        picture.doubleTap()
        saved("the zoom back by two taps") { $0[1].zoom == 1 }

        // Everything but the Shot that was changed alone.
        tap("Alle Shots")
        startMoving()
        push(tile(3), 20)
        saved("all Shots") { $0[0].cx < 0.47 && $0[2].cx == $0[0].cx && $0[1].cx == cx && !$0[0].isChangedByHand }
        tap("Fertig")

        // Split and join, each a step of its own.
        tap("Shot 3")
        tap("Shot teilen oder verbinden")
        text("Schnitt korrigieren")
        for _ in 0 ..< 3 { tap("Ein Bild später") }
        tap("Hier teilen")
        text("Geteilt. Shot 4 beginnt hier.")
        XCTAssertEqual(try starts, [0, 90, 160, 164])
        XCTAssert(app.buttons["Shot 4"].isSelected)
        tap("Shot teilen oder verbinden")
        tap("Mit vorherigem Shot verbinden")
        text("Mit dem vorherigen Shot verbunden.")
        XCTAssertEqual(try starts, [0, 90, 160])
        tap("Rückgängig")
        wait("undo of the join") { (try? starts) == [0, 90, 160, 164] }
        tap("Rückgängig")
        wait("undo of the split") { (try? starts) == [0, 90, 160] }
        XCTAssert(app.buttons["Shot 3"].isSelected)

        tap("Mehr")
        tap("Wie vorheriger Shot, Ausschnitt von Shot 2 übernehmen")
        saved("the same as before") { $0[2].cx == cx && $0[2].isChangedByHand }
        tap("Mehr")
        tap("Zurücksetzen, Ausschnitt wieder in die Mitte")
        saved("the centre") { $0[2] == Placed(cx: 0.5, zoom: 1, isChangedByHand: false) }

        // The film.
        tap("Export")
        text("Exportieren")
        tap("Exportieren")
        XCTAssert(app.buttons["In Fotos sichern"].waitForExistence(timeout: 180))
        let film = try XCTUnwrap(projectFolder).appending(path: "export.mp4")
        let track = try finished { try await AVURLAsset(url: film).loadTracks(withMediaType: .video).first?.load(.naturalSize, .timeRange) }
        let (size, length) = try XCTUnwrap(track)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        XCTAssertEqual(length.duration.seconds, 270.0 / 25, accuracy: 0.001)

        tap("In Fotos sichern")
        allowPhotos()
        XCTAssert(app.buttons["In Fotos gesichert"].waitForExistence(timeout: 60))

        tap("Löschen")
        app.sheets.buttons["Löschen"].firstMatch.tap()
        wait("deleting", timeout: 10) { !exists(film) }
        tap("Zurück")
        XCTAssert(app.buttons["Shot 3"].waitForExistence(timeout: 10))
    }

    /// Position and zoom in one step. The button is above the bar, where the thumb is, with the others.
    func testBackToTheCentre() throws {
        try open(TestVideo(scenes: [90, 70]), count: 2)
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 20))
        let reset = app.buttons["Ausschnitt zurücksetzen"], look = app.buttons["Ganzes Bild zeigen"], centre = Placed(cx: 0.5, zoom: 1, isChangedByHand: false)
        XCTAssert(reset.exists && !reset.isEnabled)
        for button in [reset, look, app.buttons["overlay"]] {
            XCTAssertGreaterThan(button.frame.minX, app.frame.width * 0.8)
            XCTAssertGreaterThan(button.frame.minY, picture.frame.midY)
            XCTAssertLessThanOrEqual(button.frame.maxY, position.frame.minY)
        }
        drag(-120)
        saved("the drag") { $0[1].cx > 0.55 }
        picture.pinch(withScale: 2, velocity: 2)
        saved("the zoom") { $0[1].zoom > 1.3 }
        let before = try placed
        reset.tap()
        saved("the centre") { $0 == [centre, centre] }
        text("Ausschnitt zurückgesetzt")
        XCTAssertFalse(reset.isEnabled)
        tap("Rückgängig")
        saved("undo") { $0 == before }
        XCTAssert(reset.isEnabled)

        // From another Mode and in the Whole View as well.
        tap("Bewegung")
        XCTAssert(app.buttons["Fertiges Bild zeigen"].waitForExistence(timeout: 5))
        reset.tap()
        saved("the centre again") { $0 == [centre, centre] }
        XCTAssert(app.buttons["Manuell"].isSelected && !reset.isEnabled)
        tap("Rückgängig")

        // The narrowest screen, with a message, in large text too.
        for look in [Look.dark, .large] {
            launch(look: look, width: 320)
            openFirstProject()
            tap("Shot 1")
            XCTAssert(picture.waitForExistence(timeout: 20))
            // There is no room for "von 2", but it is still read.
            words("Shot 1 von 2")
            picture.pinch(withScale: 2.2, velocity: 2)
            let message = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Wird weicher'")).firstMatch
            XCTAssert(message.waitForExistence(timeout: 5))
            XCTAssert(reset.isHittable)
            XCTAssertLessThanOrEqual(message.frame.maxX, reset.frame.minX)
            XCTAssertLessThanOrEqual(reset.frame.maxX, picture.frame.maxX)
            XCTAssertLessThanOrEqual(app.buttons["Ganzes Bild zeigen"].frame.maxY, position.frame.minY)
            sleep(1)
            picture("editor-knoepfe-320-\(look)")
            tap("Rückgängig")
        }
    }

    /// The bar runs over the Shot or over the whole video, and stays so when another Shot is picked.
    func testTheBar() throws {
        try open(TestVideo(scenes: [90, 70, 110]), count: 3)
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 20))
        // Everything for the thumb is below the picture.
        let strip = app.buttons["Shot 2"].frame, scissors = app.buttons["Shot teilen oder verbinden"].frame
        XCTAssertLessThanOrEqual(picture.frame.maxY, strip.minY)
        XCTAssertLessThanOrEqual(strip.maxY, app.buttons["Manuell"].frame.minY)
        XCTAssertLessThanOrEqual(app.buttons["Autoframe"].frame.maxX, scissors.minX)
        XCTAssertEqual(scissors.midY, app.buttons["Manuell"].frame.midY, accuracy: 1)
        XCTAssertFalse(app.buttons["Alle Shots zusammen"].exists)

        let button = app.buttons["bar-switch"], value = { self.position.value as? String ?? "" }
        let isWhole = "Leiste zeigt das ganze Video, auf den Shot umschalten", isShot = "Leiste zeigt den Shot, auf das ganze Video umschalten"
        XCTAssertEqual(button.label, isShot)
        XCTAssertEqual(position.label, "Stelle im Shot")
        XCTAssert(value().hasSuffix("von 2,8\u{a0}s"), value())
        button.tap()
        XCTAssertEqual(button.label, isWhole)
        XCTAssertEqual(position.label, "Stelle im Video")
        XCTAssertEqual(value(), "3,6\u{a0}s von 10,8\u{a0}s")

        // The Shot goes with the finger.
        let at = { (x: CGFloat) in self.position.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)) }
        at(0.35).press(forDuration: 0.05, thenDragTo: at(0.9), withVelocity: .default, thenHoldForDuration: 0.1)
        wait("the last Shot") { app.buttons["Shot 3"].isSelected }
        at(0.1).tap()
        wait("the first Shot") { app.buttons["Shot 1"].isSelected }
        tap("Shot 2")
        XCTAssertEqual(button.label, isWhole)
        XCTAssertEqual(value(), "3,6\u{a0}s von 10,8\u{a0}s")
        button.tap()
        XCTAssert(value().hasSuffix("von 2,8\u{a0}s"), value())
        XCTAssert(app.buttons["Shot 2"].isSelected)
    }

    /// The video goes on into the next Shot, and stays in one if that is wanted.
    func testPlaying() throws {
        try open(TestVideo(scenes: [50, 50, 100]), count: 3)
        tap("Von vorn ansehen")
        XCTAssert(app.buttons["Pause"].waitForExistence(timeout: 20))
        wait("the next Shot", timeout: 30) { app.buttons["Shot 3"].isSelected }
        wait("the end", timeout: 30) { app.buttons["Abspielen"].exists }

        tap("Shot 1")
        tap("Mehr")
        let again = app.switches.firstMatch
        XCTAssert(again.waitForExistence(timeout: 10))
        again.tap()
        closeSheet(with: again)
        tap("Abspielen")
        sleep(5)
        XCTAssert(app.buttons["Pause"].exists && app.buttons["Shot 1"].isSelected)

        // In the background it stops, and afterwards everything is there again.
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssert(app.buttons["Abspielen"].waitForExistence(timeout: 10))
        drag(-120)
        saved("a drag afterwards") { $0[0].cx > 0.55 }
        sleep(1)
        picture("nach-dem-hintergrund")
        let before = position.value as? String
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        XCTAssertNotEqual(position.value as? String, before)
        tap("Abspielen")
        XCTAssert(app.buttons["Pause"].waitForExistence(timeout: 10))
    }

    /// It is made again, and nothing the user did is lost.
    func testDamagedPreviewCopy() throws {
        try open(TestVideo(scenes: [90, 70, 200]), count: 3)
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 20))
        drag(-120)
        saved("the drag") { $0[1].cx > 0.55 }
        let before = try placed
        app.terminate()

        let piece = try XCTUnwrap(projectFolder).appending(path: "proxy/0001.mov")
        try FileManager.default.removeItem(at: piece)
        launch()
        app.cells.buttons.firstMatch.tap()
        text("Die Vorschau lässt sich nicht öffnen")
        app.terminate()

        // Whoever is in the export by then is not disturbed.
        launch(stall: "preview")
        app.cells.buttons.firstMatch.tap()
        tap("Export")
        XCTAssert(app.buttons["Exportieren"].waitForExistence(timeout: 4))
        sleep(8)
        XCTAssert(app.buttons["Exportieren"].exists)
        tap("Zurück")
        text("Die Vorschau lässt sich nicht öffnen")
        picture("vorschau-fehlt")
        tap("Noch einmal versuchen")
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 60))
        wait("the missing piece") { exists(piece) }
        XCTAssertEqual(try placed, before)
    }

    /// Photos gets the film that was on screen, and nothing is said about the one that was made meanwhile.
    func testNewFilmWhileTheLastOneIsSaved() throws {
        let sign = folder.appending(path: "save"), taken = folder.appending(path: "save.mp4")
        try open(TestVideo(scenes: [60, 60]), count: 2, holdSaving: sign)
        tap("Export")
        tap("Exportieren")
        XCTAssert(app.buttons["In Fotos sichern"].waitForExistence(timeout: 120))
        text("Fertig")
        let film = try XCTUnwrap(projectFolder).appending(path: "export.mp4")
        let first = try Data(contentsOf: film)
        tap("In Fotos sichern")
        tap("Zurück")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Maximal'")).firstMatch.tap()
        tap("Exportieren")
        text("Fertig", timeout: 120)
        let second = try Data(contentsOf: film)
        XCTAssertNotEqual(first, second)

        try Data().write(to: sign)
        allowPhotos()
        wait("the film for Photos", timeout: 20) { (try? Data(contentsOf: taken)) == first }
        sleep(5)
        XCTAssert(app.buttons["In Fotos sichern"].isEnabled)
        XCTAssertFalse(app.buttons["In Fotos gesichert"].exists)
        tap("Zurück")
        tap("Letzten Export ansehen")
        text("Letzter Export")
    }

    func testExportInTheBackground() throws {
        try open(TestVideo(scenes: [90, 70, 110]), count: 3, holdExport: 100, named: "Grachtenfilm_final.mov")
        tap("Export")
        tap("Exportieren")
        text("Video wird erstellt")
        wait("the time that is left", timeout: 60) { app.descendants(matching: .any)["progress"].firstMatch.label.contains("noch") }
        picture("export-laeuft-dark")
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        text("Export unterbrochen")
        picture("export-unterbrochen-dark")
        let folder = try XCTUnwrap(projectFolder)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).filter { $0.hasPrefix("export") }, [])
        tap("Noch einmal exportieren")
        XCTAssert(app.buttons["In Fotos sichern"].waitForExistence(timeout: 180))
        sleep(1)
        picture("fertig-dark")

        // Cancelling keeps the film from before.
        tap("Zurück")
        XCTAssert(app.buttons["Letzten Export ansehen"].exists)
        XCTAssert(exists(folder.appending(path: "export.mp4")))

        for look in [Look.light, .small, .large] {
            launch(holdExport: 100, look: look)
            app.cells.buttons.firstMatch.tap()
            tap("Export")
            tap("Letzten Export ansehen")
            XCTAssert(app.buttons["In Fotos sichern"].waitForExistence(timeout: 10))
            sleep(1)
            picture("fertig-\(look)")
            tap("Zurück")
            tap("Exportieren")
            wait("the time that is left", timeout: 60) { app.descendants(matching: .any)["progress"].firstMatch.label.contains("noch") }
            picture("export-laeuft-\(look)")
            XCUIDevice.shared.press(.home)
            sleep(2)
            app.activate()
            text("Export unterbrochen")
            picture("export-unterbrochen-\(look)")
        }
    }

    // MARK: Every screen, for a look next to the mockups

    private static let scenes = [150, 200, 150, 115, 60, 110, 75, 145, 135, 140, 80, 160]

    private func show(_ look: Look) throws {
        text("Deine Videos")
        app.cells.buttons.firstMatch.tap()
        XCTAssert(app.buttons["Shot 4"].waitForExistence(timeout: 20))
        sleep(2)
        picture("uebersicht-\(look)")
        if look == .large { app.swipeUp() }
        startMoving()
        tap("Einzeln")
        tap("Shot 4")
        push(oneMoving, 40)
        sleep(1)
        picture("verschieben-einzeln-\(look)")
        tap("Alle")
        push(tile(3), -15)
        sleep(1)
        picture("verschieben-alle-\(look)")
        tap("Rückgängig")
        tap("Rückgängig")
        tap("Fertig")
        tap("Shot 4")
        XCTAssert(picture.waitForExistence(timeout: 10))
        sleep(1)
        picture("editor-b-\(look)")
        app.buttons["bar-switch"].tap()
        sleep(1)
        picture("editor-ganzes-video-\(look)")
        app.buttons["bar-switch"].tap()
        tap("Ganzes Bild zeigen")
        sleep(1)
        picture("editor-a-\(look)")
        tap("Fertiges Bild zeigen")

        tap("Mehr")
        XCTAssert(app.buttons["Teilen oder verbinden, Falls ein Schnitt fehlt oder zu viel ist"].waitForExistence(timeout: 10))
        sleep(1)
        picture("blatt-mehr-\(look)")
        tap("Teilen oder verbinden, Falls ein Schnitt fehlt oder zu viel ist")
        text("Schnitt korrigieren")
        sleep(2)
        picture("blatt-teilen-\(look)")
        closeSheet(with: app.staticTexts["Schnitt korrigieren"])

        tap("Shot 3")
        picture.pinch(withScale: 2.2, velocity: 2)
        sleep(1)
        picture("hinweis-pixel-\(look)")
        tap("Export")
        XCTAssert(app.buttons["Exportieren"].waitForExistence(timeout: 10))
        sleep(1)
        picture("export-\(look)")
        tap("Zurück")
        tap("Rückgängig")
        tap("Zurück")
    }

    func testScreens() throws {
        let file = try video(TestVideo(scenes: Self.scenes, size: CGSize(width: 1920, height: 1080)), named: "Grachtenfilm_final.mov")
        launch(file: file)
        importVideo()
        overview(12)
        tap("Zurück")
        for look in Look.allCases {
            launch(file: file, look: look)
            try show(look)
        }
        launch(file: file)
        text("Deine Videos")
        app.cells.buttons.firstMatch.tap()
        tap("Shot 4")
        XCTAssert(picture.waitForExistence(timeout: 10))
        pictureMeanwhile("ansicht-fertig") { hold(movedBy: -110) }
        tap("Ganzes Bild zeigen")
        pictureMeanwhile("ganzes-bild-am-rand") { hold(movedBy: 150) }
        tap("Fertiges Bild zeigen")
        pictureMeanwhile("zoom-finger") { picture.pinch(withScale: 1.8, velocity: 0.2) }
    }

    /// Only for a video in HDR the export says what becomes of it. The film is what it says.
    func testExportOfHDR() throws {
        try open(TestVideo(scenes: [90, 70], size: CGSize(width: 1920, height: 1080), isHDR: true), count: 2, named: "Grachtenfilm_final.mov")
        for look in Look.allCases {
            launch(look: look)
            openFirstProject()
            tap("Export")
            XCTAssert(app.buttons["H.264, Läuft überall, HDR wird zu normalen Farben"].waitForExistence(timeout: 20))
            XCTAssert(app.buttons["HEVC, 10 Bit, Bleibt HDR, nicht für jedes Gerät"].exists)
            // Not with what is in front: the sign that keeps “Bilder/s” in one line is not found.
            words("s, HDR")
            sleep(1)
            picture("export-hdr-\(look)")
        }
        launch()
        openFirstProject()
        for (file, transfer) in [("H.264, Läuft überall, HDR wird zu normalen Farben", AVVideoTransferFunction_ITU_R_709_2), ("HEVC, 10 Bit, Bleibt HDR, nicht für jedes Gerät", AVVideoTransferFunction_ITU_R_2100_HLG)] {
            tap("Export")
            tap(file)
            tap("Exportieren")
            XCTAssert(app.buttons["In Fotos sichern"].waitForExistence(timeout: 180))
            let film = try XCTUnwrap(projectFolder).appending(path: "export.mp4")
            let format = try finished { try await AVURLAsset(url: film).loadTracks(withMediaType: .video).first?.load(.formatDescriptions).first }
            XCTAssertEqual(try XCTUnwrap(format).extensions[.transferFunction]?.propertyListRepresentation as? String, transfer)
            tap("Weiter bearbeiten")
        }
    }

    /// Tall, and nearly as high as it is wide.
    func testOtherSources() throws {
        for (name, size, target) in [("quelle-hochkant", CGSize(width: 360, height: 640), "1:1"), ("quelle-opengate", CGSize(width: 1080, height: 720), "9:16")] {
            launch(file: try video(TestVideo(scenes: [60, 60], size: size), named: name + ".mov"))
            tap(target)
            importVideo()
            tap("Shot 2")
            XCTAssert(picture.waitForExistence(timeout: 20))
            tap("Ganzes Bild zeigen")
            sleep(1)
            picture(name)
            tap("Shot teilen oder verbinden")
            text("Schnitt korrigieren")
            sleep(1)
            picture(name + "-teilen")
        }
    }

    func testAccessibility() throws {
        try open(TestVideo(scenes: [60, 60]), count: 2)
        let audit = { try self.app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) }
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 10))
        try audit()
        tap("Shot teilen oder verbinden")
        text("Schnitt korrigieren")
        try audit()
        tap("Abbrechen")
        tap("Export")
        text("Exportieren")
        XCTAssert(app.buttons["H.264, Läuft überall"].exists && app.buttons["HEVC, 10 Bit, Zum Weiterbearbeiten, nicht für jedes Gerät"].exists)
        try audit()
    }
}
