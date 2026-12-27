// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import XCTest

/// What can be done while the search for Cuts is running. It stands still where a test needs that.
final class SearchTests: EditorCase {
    /// Three pieces of the Proxy: 300, 300 and 20 frames.
    private static let short = TestVideo(scenes: [120, 100, 140, 90, 110, 60])
    private let waiting = "Wird noch gesucht, gleich geht es weiter"

    private func open(_ video: TestVideo = short, hold: Int? = 400, breakSearch: Int? = nil, brake: Bool = false) throws {
        launch(file: try self.video(video, named: "Grachtenfilm_final.mov"), hold: hold, breakSearch: breakSearch, brake: brake)
        importVideo()
        editorOpensByItself()
        XCTAssert(app.buttons["Shot 1"].isSelected)
    }

    private func goOnSearching() throws { try Data().write(to: goOn) }

    private func has(_ words: String) -> Bool { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists }

    /// Moves, splits, undoes, waits for the rest and exports.
    func testChangesDuringTheSearchAreInTheFilm() throws {
        try open()
        words("von bisher 3")
        XCTAssertEqual(try starts, [0, 120, 220])
        tap("Shot 2")
        drag(-120)
        saved("the drag") { $0[1].cx > 0.55 && $0[1].isChangedByHand }
        let second = try placed[1]
        tap("Rückgängig")
        saved("undo") { $0[1].cx == 0.5 }
        tap("Wiederholen")
        saved("redo") { $0[1] == second }

        // The last Shot, whose end nobody knows.
        tap("Shot 3")
        tap("Shot teilen oder verbinden")
        for _ in 0 ..< 3 { tap("Ein Bild später") }
        tap("Hier teilen")
        text("Geteilt. Shot 4 beginnt hier.")
        XCTAssertEqual(try starts, [0, 120, 220, 224])
        drag(120)
        saved("the drag of the last Shot") { $0[3].cx < 0.45 && $0[2].cx == 0.5 }
        let last = try placed[3]
        tap("Nächster Shot")
        words("So weit ist die Suche noch nicht.")
        XCTAssert(app.buttons["Shot 4"].isSelected)

        tap("Export")
        words("Exportieren geht, sobald alle Schnitte gefunden sind.")
        XCTAssertFalse(app.buttons["Exportieren"].exists)
        XCTAssert(picture.exists)
        tap("Alle Shots")
        inOverview()
        XCTAssert(tile(4).exists && searchTile.exists)
        tap("Export")
        words("Exportieren geht, sobald alle Schnitte gefunden sind.")
        XCTAssertFalse(app.buttons["Exportieren"].exists)

        try goOnSearching()
        wait("the end of the search") { (try? project()["state"] as? String) == "ready" }
        ready(7)
        XCTAssertEqual(try starts, [0, 120, 220, 224, 360, 450, 560])
        let all = try placed
        XCTAssertEqual(all[1], second)
        XCTAssertEqual(all[3], last)
        XCTAssertEqual(all.filter(\.isChangedByHand).count, 2)

        // The steps from before are still there.
        tap("Shot 4")
        tap("Rückgängig")
        saved("undo afterwards") { $0[3].cx == 0.5 }
        tap("Export")
        tap("Exportieren")
        XCTAssert(app.buttons["In Fotos sichern"].waitForExistence(timeout: 180))
        let film = try XCTUnwrap(projectFolder).appending(path: "export.mp4")
        let track = try finished { try await AVURLAsset(url: film).loadTracks(withMediaType: .video).first?.load(.timeRange) }
        XCTAssertEqual(try XCTUnwrap(track).duration.seconds, 620.0 / 25, accuracy: 0.001)
    }

    /// What is found later has the Crop of all the others.
    func testMovingAllDuringTheSearch() throws {
        try open()
        tap("Shot 2")
        drag(-120)
        saved("the drag of one") { $0[1].cx > 0.55 }
        tap("Alle Shots")
        startMoving()
        sleep(1)
        picture("verschieben-alle-suche")
        push(tile(1), 25)
        saved("all Shots so far") { $0[0].cx < 0.45 && $0[2] == $0[0] && $0[1].cx > 0.55 }
        let all = try placed[0]
        try goOnSearching()
        wait("the end of the search") { (try? project()["state"] as? String) == "ready" }
        XCTAssertEqual(try placed.count, 6)
        XCTAssert(try placed.enumerated().allSatisfy { $0.offset == 1 || $0.element == all })
        // Still the same step.
        tap("Rückgängig")
        saved("undo") { $0.enumerated().allSatisfy { $0.offset == 1 || $0.element.cx == 0.5 } }
    }

    /// The last picture stays, and it goes on by itself, also if the search gives way to the player.
    func testPlayingCatchesUpWithTheSearch() throws {
        try open(brake: true)
        tap("Shot 3")
        tap("Abspielen")
        words(waiting)
        XCTAssert(app.buttons["Pause"].exists)
        XCTAssert(app.buttons["Shot 3"].isSelected)
        try goOnSearching()
        wait("the next Shot", timeout: 60) { app.buttons["Shot 4"].exists && app.buttons["Shot 4"].isSelected }
        XCTAssertFalse(has(waiting))
        wait("the end of the video", timeout: 90) { app.buttons["Abspielen"].exists }
        XCTAssert(app.buttons["Shot 6"].isSelected)
        XCTAssertEqual(try project()["state"] as? String, "ready")
    }

    func testTheBrake() throws {
        try open(TestVideo(scenes: Array(repeating: 200, count: 18)), hold: 700, brake: true)
        words("von bisher 3", timeout: 60)
        tap("Abspielen")
        XCTAssert(app.buttons["Pause"].waitForExistence(timeout: 10))
        try goOnSearching()
        sleep(1)
        let share = searchTile.value as? String
        XCTAssertNotNil(share)
        sleep(4)
        XCTAssertEqual(searchTile.value as? String, share)
        XCTAssert(app.buttons["Pause"].exists)
        tap("Pause")
        wait("the search", timeout: 30) { searchTile.value as? String != share }
        overview(18)
    }

    /// A Cut just before the end of a piece is found with the next one. It lies in front of the frame that is seen then.
    func testAFingerKeepsItsShot() throws {
        try open(TestVideo(scenes: [297, 200, 123]))
        words("von bisher 1")
        // The bar goes up to about three quarters as long as the end is not known.
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let sign = goOn
        let timer = Timer(timeInterval: 2, repeats: false) { _ in try? Data().write(to: sign) }
        RunLoop.main.add(timer, forMode: .common)
        let start = picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -120, dy: 0)), withVelocity: .fast, thenHoldForDuration: 15)
        XCTAssertEqual(try starts, [0, 297, 497], "the search was not fast enough for this test")
        XCTAssert(app.buttons["Shot 1"].isSelected)
        saved("the drag") { $0[0].cx > 0.55 && $0[0].isChangedByHand && $0[1].cx == 0.5 && !$0[1].isChangedByHand }
    }

    func testRepeatingTheLastShot() throws {
        try open()
        tap("Shot 3")
        tap("Mehr")
        let again = app.switches.firstMatch
        XCTAssert(again.waitForExistence(timeout: 10))
        again.tap()
        closeSheet(with: again)
        tap("Abspielen")
        // More than three times.
        for _ in 0 ..< 12 {
            sleep(1)
            XCTAssertFalse(has(waiting))
        }
        XCTAssert(app.buttons["Pause"].exists)
        try goOnSearching()
        wait("the end of the search") { (try? project()["state"] as? String) == "ready" }
        sleep(8)
        XCTAssert(app.buttons["Pause"].exists && app.buttons["Shot 3"].isSelected)
    }

    func testClosedAndDeletedDuringTheSearch() throws {
        try open(TestVideo(scenes: Array(repeating: 200, count: 18)), hold: 700)
        tap("Alle Shots")
        tap("Zurück")
        openFirstProject()
        XCTAssert(picture.waitForExistence(timeout: 30))
        // It is searching now, nothing holds it any more.
        tap("Alle Shots")
        tap("Zurück")
        text("Deine Videos")
        guard !hasFailed else { return }
        app.cells.buttons.firstMatch.swipeLeft()
        tap("Löschen")
        text("Dein Video in einem anderen Format")
        sleep(3)
        XCTAssertEqual(folders, [])
    }

    /// What was found stays and can be edited, and it can go on.
    func testFailedSearch() throws {
        try open(hold: nil, breakSearch: 400)
        XCTAssert(app.buttons["Weitersuchen"].firstMatch.waitForExistence(timeout: 30))
        try audit()
        tap("Shot 2")
        drag(-120)
        saved("the drag") { $0[1].cx > 0.55 }
        let second = try placed[1]
        // Nothing comes behind the last Shot, so the player does not wait for it.
        tap("Shot 3")
        tap("Abspielen")
        sleep(8)
        XCTAssert(app.buttons["Abspielen"].exists)
        XCTAssertFalse(has(waiting))
        app.terminate()

        for (look, width) in Look.allCases.map({ ($0, nil) }) + [(.large, 320 as Int?)] {
            launch(breakSearch: 400, look: look, width: width)
            openFirstProject()
            XCTAssert(app.buttons["Weitersuchen"].firstMatch.waitForExistence(timeout: 30))
            sleep(1)
            let name = width.map(String.init) ?? look.rawValue
            picture("editor-suche-steht-\(name)")
            // On the picture, not the tile in the strip. The word is in one line.
            let button = app.buttons.matching(identifier: "Weitersuchen").allElementsBoundByIndex.map(\.frame).first { $0.maxY < position.frame.maxY }
            XCTAssertLessThan(button?.height ?? .infinity, 50, name)
            tap("Alle Shots")
            sleep(1)
            picture("uebersicht-suche-steht-\(name)")
        }
        try audit()

        // While all Shots are moved, every finger in the list is for them, but a tap on the tile behind them goes on.
        launch(breakSearch: 400)
        openFirstProject()
        tap("Alle Shots")
        startMoving()
        // In "Einzeln" the fingers are on the picture below, so the words with their button stay above the list.
        let words = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Die Shots bis hierher kannst du schon bearbeiten.'")).firstMatch
        tap("Einzeln")
        guard !hasFailed else { return }
        XCTAssert(words.waitForExistence(timeout: 10))
        tap("Alle")
        XCTAssert(words.waitForNonExistence(timeout: 10))
        let tile = app.buttons["Weitersuchen"].firstMatch
        XCTAssert(tile.waitForExistence(timeout: 30))
        guard !hasFailed else { return }
        tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        wait("the end of the search") { (try? project()["state"] as? String) == "ready" }
        stopMoving()
        ready(6)
        XCTAssertEqual(try starts, [0, 120, 220, 360, 450, 560])
        XCTAssertEqual(try placed[1], second)
    }

    /// The finished pieces come first in every new try. That is no progress, so at some point it says that it has stopped.
    func testTheDecoderStaysAway() throws {
        launch(file: try video(Self.short), stall: "searching", breakSearch: 301)
        importVideo()
        editorOpensByItself()
        let button = app.buttons["Weitersuchen"].firstMatch
        XCTAssert(button.waitForExistence(timeout: 45), "it never gives up")
        tap("Weitersuchen")
        XCTAssert(button.waitForNonExistence(timeout: 5))
        XCTAssert(button.waitForExistence(timeout: 45), "it never gives up again")
        tap("Alle Shots")
        // Nobody says that the video is damaged.
        words("ging es nicht weiter. Versuch es noch einmal. Die Shots bis hierher kannst du schon bearbeiten.")
        guard !hasFailed else { return }
        try goOnSearching()
        tap("Weitersuchen")
        ready(6, timeout: 60)
    }

    /// Then there is nothing to edit yet.
    func testFailedBeforeTheFirstPiece() throws {
        launch(file: try video(Self.short), breakSearch: 100)
        importVideo()
        tap("Noch einmal versuchen", timeout: 60)
        overview(6)
    }

    // MARK: Every screen, for a look next to the mockups

    /// The name of a file is what it is.
    private func audit() throws {
        try audit { $0.element?.label == "Grachtenfilm_final.mov" }
    }

    func testScreens() throws {
        let scenes = [150, 200, 150, 115, 60, 110, 75, 145, 135, 140, 80, 160]
        let file = try video(TestVideo(scenes: scenes, size: CGSize(width: 1920, height: 1080)), named: "Grachtenfilm_final.mov")
        for look in Look.allCases {
            launch(file: file, hold: 180, look: look)
            if folders.isEmpty { importVideo() } else { openFirstProject() }
            text("Gleich kannst du loslegen")
            wait("the first seconds") { (app.descendants(matching: .any)["progress"].firstMatch.value as? String)?.hasPrefix("60") ?? false }
            picture("upload-\(look)")
        }
        try audit()

        for look in Look.allCases {
            launch(hold: 1000, look: look)
            openFirstProject()
            words("von bisher 8", timeout: 120)
            tap("Shot 4")
            sleep(2)
            picture("editor-suche-\(look)")
            if look == .dark { try audit() }
            for _ in 0 ..< 4 { tap("Nächster Shot") }
            tap("Abspielen")
            words(waiting)
            sleep(1)
            picture("editor-suche-ende-\(look)")
            tap("Pause")
            app.buttons["bar-switch"].tap()
            sleep(1)
            picture("ganzes-video-suche-\(look)")
            app.buttons["bar-switch"].tap()
            tap("Alle Shots")
            inOverview()
            sleep(1)
            picture("uebersicht-suche-\(look)")
            if look == .dark { try audit() }
            tap("Export")
            words("Exportieren geht, sobald alle Schnitte gefunden sind.")
            picture("export-gesperrt-\(look)")
        }

        // A wide tile.
        launch(file: file, hold: 1000)
        tap("16:9")
        importVideo()
        words("von bisher 8", timeout: 120)
        sleep(1)
        picture("editor-suche-16-9")
        tap("Alle Shots")
        sleep(1)
        picture("uebersicht-suche-16-9")
    }
}
