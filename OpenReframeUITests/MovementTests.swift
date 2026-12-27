// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// The Mode "Bewegung": both boxes under real fingers, what is suggested for them, and what holds them back.
final class MovementTests: EditorCase {
    private struct End: Equatable {
        var cx: Double
        var cy: Double
        var s: Double
    }

    private struct Moving: Equatable {
        var mode: String
        var start: End
        var end: End
        var zoom: Double
    }

    /// When it goes its way, as stored. Nil is the edge of the Shot.
    private struct Timing: Equatable {
        var first: Int?
        var last: Int?
        var curve = "soft"
    }

    private var mode: XCUIElement { app.buttons["Bewegung"] }
    private var start: XCUIElement { app.buttons["set-start"] }
    private var end: XCUIElement { app.buttons["set-end"] }
    private var curve: XCUIElement { app.buttons["curve"] }
    private var bar: XCUIElement { app.buttons["bar-switch"] }
    private let reverse = "Start und Ende tauschen, Die Bewegung läuft dann andersherum"

    /// The Movement of a Shot, as it is on the disk. Nil if it never had one.
    private func moving(_ number: Int) throws -> Moving? {
        let shot = try shots[number - 1]
        guard let framing = (shot["framings"] as? [String: Any])?["movement"] as? [String: Any], let path = framing["path"] as? [String: [String: Double]] else { return nil }
        let end = { (name: String) throws -> End in
            let end = try XCTUnwrap(path[name])
            return End(cx: try XCTUnwrap(end["cx"]), cy: try XCTUnwrap(end["cy"]), s: try XCTUnwrap(end["s"]))
        }
        return Moving(mode: try XCTUnwrap(shot["mode"] as? String), start: try end("start"), end: try end("end"), zoom: try XCTUnwrap(framing["zoom"] as? Double))
    }

    private func timing(_ number: Int) throws -> Timing {
        let framing = try XCTUnwrap((shots[number - 1]["framings"] as? [String: Any])?["movement"] as? [String: Any])
        guard let timing = framing["timing"] as? [String: Any] else { return Timing() }
        return Timing(first: timing["first"] as? Int, last: timing["last"] as? Int, curve: try XCTUnwrap(timing["curve"] as? String))
    }

    private func timed(_ what: String, _ number: Int, line: UInt = #line, _ isRight: (Timing) -> Bool) {
        wait(what, timeout: 10, line: line) { (try? timing(number)).map(isRight) ?? false }
    }

    private func kept(_ what: String, _ number: Int, timeout: TimeInterval = 10, line: UInt = #line, _ isRight: (Moving) -> Bool) {
        wait(what, timeout: timeout, line: line) { (try? moving(number)).map(isRight) ?? false }
    }

    private func open(_ video: TestVideo, count: Int, holdAutoframe: Int? = nil, look: Look = .dark) throws {
        launch(file: try self.video(video, named: "Grachtenfilm_final.mov"), holdAutoframe: holdAutoframe, look: look)
        importVideo()
        overview(count)
    }

    /// A place in the whole picture, by shares of it. It lies above the middle of the stage.
    private func place(_ x: Double, _ y: Double, ratio: Double = 16.0 / 9) -> XCUICoordinate {
        let stage = picture.frame, width = min(stage.width, stage.height * ratio), height = width / ratio
        let middle = stage.height / 2 - min(stage.height - height, 240) / 2
        return picture.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: stage.width / 2 + (x - 0.5) * width, dy: middle + (y - 0.5) * height))
    }

    private func drag(from: (x: Double, y: Double), to: (x: Double, y: Double), holding: TimeInterval = 0.1) {
        guard !hasFailed else { return }
        place(from.x, from.y).press(forDuration: 0.05, thenDragTo: place(to.x, to.y), withVelocity: .slow, thenHoldForDuration: holding)
    }

    /// By its button, which sets its time as well, or by its box, which sets nothing.
    private func pick(_ end: XCUIElement, inBoxAt x: Double? = nil, line: UInt = #line) {
        guard !hasFailed else { return }
        if let x { place(x, 0.5).tap() } else { end.tap() }
        wait("picking an end", timeout: 5, line: line) { end.isSelected }
    }

    private func go(to position: Double) {
        guard !hasFailed else { return }
        self.position.coordinate(withNormalizedOffset: CGVector(dx: position, dy: 0.5)).tap()
    }

    private func choose(_ overlay: String, line: UInt = #line) {
        tap("Oberfläche einer App über dem Bild", line: line)
        tap(overlay, line: line)
        wait("the choice of \(overlay)", timeout: 5, line: line) { !app.buttons["Aus"].exists }
    }

    func testBothEnds() throws {
        try open(TestVideo(scenes: [100, 60], pictures: [0: .shapes, 1: .shapes]), count: 2)
        tap("Shot 1")
        XCTAssert(picture.waitForExistence(timeout: 20))
        // The scissors stay at the right.
        XCTAssertLessThan(app.buttons["Autoframe"].frame.maxX, mode.frame.midX)
        XCTAssertLessThanOrEqual(mode.frame.maxX, app.buttons["Shot teilen oder verbinden"].frame.minX)
        XCTAssertFalse(start.exists)

        // It begins at the present Crop, and the whole picture is seen.
        mode.tap()
        kept("the Movement", 1) { $0.mode == "movement" && $0.start == End(cx: 0.5, cy: 0.5, s: 1) && $0.end.cx < 0.4 && $0.end.s < 1 }
        XCTAssert(mode.isSelected && start.exists && end.exists && curve.exists && bar.exists)
        XCTAssert(app.buttons["Fertiges Bild zeigen"].exists)
        let first = try XCTUnwrap(moving(1))
        // Nothing is found here, so this stays and says how it works.
        words("Zieh Start und Ende dorthin, wo du sie haben willst. Mit zwei Fingern änderst du die Größe.")
        try audit()

        // A finger on a box moves only that end, and is one step.
        drag(from: (first.end.cx, 0.5), to: (first.end.cx - 0.06, 0.5))
        kept("the end alone", 1) { $0.start == first.start && abs($0.end.cx - first.end.cx + 0.06) < 0.02 && $0.end.s == first.end.s }
        XCTAssert(end.isSelected && !start.isSelected)
        XCTAssert(try XCTUnwrap(position.value as? String).hasPrefix("4,0"), "the last frame of the Shot")
        tap("Rückgängig")
        kept("undo of the drag", 1) { $0 == first }
        tap("Wiederholen")
        kept("redo", 1) { $0.end != first.end }
        tap("Rückgängig")

        // Two fingers size the end that is picked, and without one both.
        if !end.isSelected { pick(end, inBoxAt: first.end.cx) }
        picture.pinch(withScale: 1.5, velocity: 1)
        kept("the size of the end", 1) { $0.start == first.start && $0.end.s < first.end.s * 0.9 && $0.zoom == 1 }
        picture("bewegung-ende-gewaehlt")
        place(0.95, 0.9).tap()
        wait("no end", timeout: 5) { !end.isSelected && !start.isSelected }
        let sized = try XCTUnwrap(moving(1))
        picture.pinch(withScale: 1.5, velocity: 1)
        kept("the zoom of both", 1) { $0.start == sized.start && $0.end == sized.end && $0.zoom > 1.1 }
        // A finger beside the boxes moves both.
        drag(from: (0.95, 0.9), to: (0.9, 0.9))
        kept("both ends", 1) { $0.start.cx < sized.start.cx - 0.02 && abs($0.start.cx - $0.end.cx - (sized.start.cx - sized.end.cx)) < 1e-6 }
        tap("Rückgängig")
        place(0.95, 0.9).doubleTap()
        kept("the zoom back", 1) { $0 == sized }

        // The other way round.
        tap("Mehr")
        tap(reverse)
        kept("the other way round", 1) { $0.start == sized.end && $0.end == sized.start }
        tap("Rückgängig")
        kept("undo of that", 1) { $0 == sized }

        // The finished view belongs to one end as well.
        let overlay = app.buttons["overlay"].firstMatch
        XCTAssertFalse(overlay.exists)
        tap("Fertiges Bild zeigen")
        // It starts there already, so this only picks it.
        tap("Shot 1")
        pick(start)
        XCTAssertEqual(try timing(1), Timing())
        picture("bewegung-fertiges-bild")
        drag(-40)
        kept("the start alone", 1) { $0.start.cx > sized.start.cx && $0.end == sized.end }
        tap("Abspielen")
        wait("playing with no end picked", timeout: 10) { app.buttons["Pause"].exists && !start.isSelected }
        tap("Pause")

        // The interface of another app lies over the film only, and stands still over the moving Crop.
        XCTAssert(overlay.waitForExistence(timeout: 5))
        choose("TikTok")
        // From the start of the Shot, so that it is still running then.
        tap("Shot 1")
        tap("Abspielen")
        sleep(1)
        picture("bewegung-mit-oberflaeche")
        XCTAssertEqual(overlay.value as? String, "TikTok")
        tap("Pause")
        choose("Aus")
        // Not the start first: right after the choice is closed a button may not react, see #41.
        tap("Shot 1")
        pick(start)

        // Each Mode keeps what it has, and its view.
        let last = try XCTUnwrap(moving(1))
        tap("Manuell")
        kept("Manual", 1) { $0.mode == "manual" }
        XCTAssertEqual(try placed[0].cx, 0.5)
        XCTAssertFalse(start.exists)
        mode.tap()
        kept("the same Movement", 1) { $0 == last }

        // The other Shot was never touched, and gets both ends from this one.
        XCTAssertNil(try moving(2))
        tap("Shot 2")
        tap("Mehr")
        tap("Wie vorheriger Shot, Ausschnitt von Shot 1 übernehmen")
        kept("the same as before", 2) { $0 == last }
    }

    func testSomethingThatMoves() throws {
        try open(TestVideo(scenes: [50, 250], pictures: [0: .shapes, 1: .across]), count: 2, holdAutoframe: 1)
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 20))
        mode.tap()
        words("Sucht eine Bewegung, die passt")
        picture("bewegung-sucht")
        let first = try XCTUnwrap(moving(2))
        // Meanwhile nothing waits.
        tap("Abspielen")
        XCTAssert(app.buttons["Pause"].waitForExistence(timeout: 10))
        tap("Pause")
        try Data().write(to: autoframeGoOn)
        kept("the suggestion", 2, timeout: 60) { $0.start.cx < 0.3 && $0.end.cx > 0.7 && $0.mode == "movement" }
        let found = try XCTUnwrap(moving(2))
        pick(start, inBoxAt: found.start.cx)
        sleep(1)
        picture("bewegung-vorschlag-start")
        pick(end, inBoxAt: found.end.cx)
        sleep(1)
        picture("bewegung-vorschlag-ende")
        // Together with the Mode it is one step.
        tap("Rückgängig")
        wait("undo of all", timeout: 10) { (try? moving(2)) == .some(nil) }
        XCTAssert(app.buttons["Manuell"].isSelected && !app.buttons["Rückgängig"].isEnabled)
        tap("Wiederholen")
        kept("redo", 2) { $0 == found }
        tap("Rückgängig")

        // Whoever moves a box meanwhile keeps what he did.
        try FileManager.default.removeItem(at: autoframeGoOn)
        mode.tap()
        words("Sucht eine Bewegung, die passt")
        drag(from: (first.end.cx, 0.5), to: (first.end.cx - 0.05, 0.5))
        kept("my own end", 2) { $0.start == first.start && $0.end.cx < first.end.cx - 0.02 }
        let mine = try XCTUnwrap(moving(2))
        try Data().write(to: autoframeGoOn)
        XCTAssert(message("Sucht eine Bewegung, die passt").waitForNonExistence(timeout: 10))
        sleep(3)
        XCTAssertEqual(try moving(2), mine)

        // The search ends when nobody looks at the Shot any more, so nothing changes unseen.
        try FileManager.default.removeItem(at: autoframeGoOn)
        tap("Rückgängig")
        for way in ["Shot 1", "Alle Shots"] {
            tap("Rückgängig")
            wait("undo of the Mode", timeout: 10) { (try? moving(2)) == .some(nil) }
            mode.tap()
            words("Sucht eine Bewegung, die passt")
            tap(way)
            if way == "Alle Shots" { text("2 Shots") }
            tap("Shot 2")
            XCTAssert(picture.waitForExistence(timeout: 20))
            XCTAssertFalse(message("Sucht eine Bewegung, die passt").waitForExistence(timeout: 2))
            XCTAssertEqual(try moving(2), first)
        }

        // Whoever chooses the Mode again gets the search that was broken off. It is still the same step.
        mode.tap()
        words("Sucht eine Bewegung, die passt")
        try Data().write(to: autoframeGoOn)
        kept("the suggestion after all", 2, timeout: 60) { $0.start.cx < 0.3 && $0.end.cx > 0.7 }
        try FileManager.default.removeItem(at: autoframeGoOn)

        // The video runs on into a Shot without a Movement. The bar stays as it was until it stops.
        tap("Rückgängig")
        wait("undo once more", timeout: 10) { (try? moving(2)) == .some(nil) }
        tap("Shot 1")
        mode.tap()
        kept("the Movement of the first", 1) { $0.mode == "movement" }
        tap("Abspielen")
        wait("the next Shot", timeout: 20) { app.buttons["Shot 2"].isSelected }
        XCTAssert(start.exists && !start.isEnabled && end.exists && !curve.isEnabled)
        picture("bewegung-naechster-shot")
        tap("Pause")
        XCTAssert(start.waitForNonExistence(timeout: 5))
        XCTAssertFalse(curve.exists)
    }

    /// "[" and "]" set the time to what is seen, a box is only looked at, and the curve is one button.
    func testTime() throws {
        try open(TestVideo(scenes: [100, 60], pictures: [0: .shapes, 1: .shapes]), count: 2)
        tap("Shot 1")
        XCTAssert(picture.waitForExistence(timeout: 20))
        // In every Mode and view the buttons lie at the same place, and the bar goes to the right edge.
        let buttons = [bar, app.buttons["Ausschnitt zurücksetzen"]], places = buttons.map(\.frame)
        XCTAssertLessThan(places[1].maxY, places[0].minY)
        XCTAssertGreaterThan(position.frame.maxX, picture.frame.maxX - 30)
        mode.tap()
        kept("the Movement", 1) { $0.mode == "movement" }
        let first = try XCTUnwrap(moving(1))
        XCTAssertEqual(buttons.map(\.frame), places)
        XCTAssertLessThan(curve.frame.maxY, places[1].minY)
        XCTAssertGreaterThan(end.frame.maxX, picture.frame.maxX - 10)
        XCTAssertEqual(start.label, "Start hierher setzen, jetzt bei 0,0\u{a0}s")
        XCTAssertEqual(end.label, "Ende hierher setzen, jetzt bei 4,0\u{a0}s")

        go(to: 0.2)
        start.tap()
        words("Start bei 0,8\u{a0}s")
        timed("the start", 1) { (17 ... 23).contains($0.first ?? 0) && $0.last == nil }
        XCTAssert(start.isSelected && !end.isSelected)
        go(to: 0.7)
        end.tap()
        timed("the end", 1) { $0.first != nil && (66 ... 72).contains($0.last ?? 0) }
        XCTAssert(end.isSelected && !start.isSelected)
        XCTAssertEqual(try moving(1), first)
        let set = try timing(1)
        picture("bewegung-zeit-ende")
        try audit()
        // Whoever has set a time knows how it works.
        XCTAssertFalse(message("Zieh Start und Ende dorthin, wo du sie haben willst. Mit zwei Fingern änderst du die Größe.").waitForExistence(timeout: 4))

        // Looking at the start leaves it where it is.
        pick(start, inBoxAt: first.start.cx)
        XCTAssert(try XCTUnwrap(position.value as? String).hasPrefix("0,"))
        XCTAssertEqual(try timing(1), set)
        picture("bewegung-zeit-start")

        // Behind the end: that one goes to the end of the Shot, and all of it is one step.
        go(to: 0.8)
        start.tap()
        words("Ende am Ende des Shots")
        timed("the start behind the end", 1) { ($0.first ?? 0) > 72 && $0.last == nil }
        tap("Rückgängig")
        timed("undo of that", 1) { $0 == set }

        XCTAssertEqual(curve.label, "Tempo weich, auf linear umschalten")
        curve.tap()
        words("Tempo jetzt linear")
        timed("linear", 1) { $0 == Timing(first: set.first, last: set.last, curve: "linear") }
        XCTAssertEqual(curve.label, "Tempo linear, auf weich umschalten")
        tap("Mehr")
        XCTAssert(app.buttons[reverse].waitForExistence(timeout: 10))
        sleep(1)
        picture("bewegung-mehr")
        tap(reverse)
        kept("the other way round", 1) { $0.start == first.end && $0.end == first.start }
        timed("at the same time", 1) { $0 == Timing(first: set.first, last: set.last, curve: "linear") }

        // Over the whole video the buttons stay, and set the frame that is seen.
        bar.tap()
        XCTAssertEqual(position.label, "Stelle im Video")
        go(to: 0.05)
        start.tap()
        timed("the start from the whole video", 1) { (4 ... 12).contains($0.first ?? 0) && $0.last == set.last }
        picture("bewegung-zeit-ganzes-video")
        // A finger that goes into the next Shot changes nothing around the picture until it is lifted.
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: position.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        wait("the other Shot", timeout: 10) { app.buttons["Shot 2"].isSelected && !start.exists }
        bar.tap()

        // No Movement, so nothing to turn round.
        tap("Mehr")
        XCTAssert(app.buttons["Zurücksetzen, Ausschnitt wieder in die Mitte"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons[reverse].exists)
    }

    /// The video began in a Shot without a Movement and stands still at its end in one with it. A finger on the bar finds
    /// the marks there.
    func testBarAfterTheEndOfTheVideo() throws {
        try open(TestVideo(scenes: [50, 250], pictures: [0: .shapes, 1: .shapes]), count: 2)
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 20))
        mode.tap()
        kept("the Movement", 2) { $0.mode == "movement" }
        go(to: 0.4)
        start.tap()
        timed("the start", 2) { (145 ... 155).contains($0.first ?? 0) }
        let set = position.value as? String, share = try Double(XCTUnwrap(timing(2).first) - 50) / 249

        tap("Shot 1")
        XCTAssertFalse(start.exists)
        tap("Abspielen")
        XCTAssert(app.buttons["Pause"].waitForExistence(timeout: 10))
        wait("the end of the video", timeout: 40) { app.buttons["Abspielen"].exists && app.buttons["Shot 2"].isSelected && start.exists }
        XCTAssertNotEqual(position.value as? String, set)
        // Beside the mark, and still close enough.
        position.coordinate(withNormalizedOffset: CGVector(dx: share, dy: 0.5)).withOffset(CGVector(dx: 4, dy: 0)).tap()
        wait("the mark", timeout: 5) { position.value as? String == set }
    }

    /// Autoframe has put its suggestion in the place of a Movement. The bar has its new length before a finger is on it, and
    /// keeps it under the finger.
    func testBarAfterAutoframe() throws {
        try open(TestVideo(scenes: [50, 250], pictures: [0: .shapes, 1: .filmAndDisc("schnitt-a")]), count: 2)
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 20))
        mode.tap()
        kept("the Movement", 2) { $0.mode == "movement" }
        tap("Autoframe")
        wait("the suggestion", timeout: 60) { (try? shots[1]["mode"] as? String) == "autoframe" }
        XCTAssert(start.waitForNonExistence(timeout: 5))
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: position.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.2)
        let place = try XCTUnwrap(position.value as? String)
        XCTAssert(["8,9", "9,0", "9,1"].contains { place.hasPrefix($0) }, "the finger was at nine tenths, the picture is at \(place)")
    }

    /// The narrowest and lowest screen: two buttons beside each other, below the picture and not over the bar.
    func testLowScreen() throws {
        let file = try video(TestVideo(scenes: [150, 60], size: CGSize(width: 1920, height: 1080), pictures: [0: .film("k09")]), named: "Grachtenfilm_final.mov")
        launch(file: file)
        importVideo()
        overview(2)
        for look in [Look.dark, .light, .large] {
            launch(look: look, width: 320, height: 548)
            openFirstProject()
            tap("Shot 1")
            XCTAssert(picture.waitForExistence(timeout: 20))
            mode.tap()
            XCTAssert(end.waitForExistence(timeout: 10))
            go(to: 0.7)
            pick(end)
            let reset = app.buttons["Ausschnitt zurücksetzen"], view = app.buttons["Fertiges Bild zeigen"], screen = picture.frame
            // In large type the picture keeps less of the height, so there they may lie on its edge.
            if look != .large { XCTAssertGreaterThanOrEqual(curve.frame.minY, screen.minY + screen.width * 9 / 16 - 1) }
            XCTAssertEqual(curve.frame.midY, reset.frame.midY, accuracy: 1)
            XCTAssertEqual(view.frame.midY, bar.frame.midY, accuracy: 1)
            XCTAssertLessThanOrEqual(view.frame.maxX, bar.frame.minX)
            XCTAssertLessThanOrEqual(bar.frame.maxY, end.frame.minY)
            XCTAssert(start.frame.maxX <= position.frame.minX && position.frame.maxX <= end.frame.minX && end.frame.maxX <= screen.maxX)
            XCTAssertGreaterThan(position.frame.width, 130)
            picture("bewegung-320-\(look)")
            tap("Fertiges Bild zeigen")
            // One above the other beside the finished picture, all of them on the screen.
            let overlay = app.buttons["overlay"].firstMatch
            XCTAssert(overlay.waitForExistence(timeout: 5))
            XCTAssertEqual(overlay.frame.midX, bar.frame.midX, accuracy: 1)
            XCTAssertGreaterThanOrEqual(overlay.frame.minY, screen.minY)
            sleep(1)
            picture("bewegung-320-fertig-\(look)")
            undoAll()
        }
    }

    /// Too fast, at the edge and too short. The boxes show what will be, the file keeps what was wanted.
    func testLimits() throws {
        try open(TestVideo(scenes: [60, 200], pictures: [0: .shapes, 1: .shapes]), count: 2)
        tap("Shot 1")
        XCTAssert(picture.waitForExistence(timeout: 20))
        mode.tap()
        kept("the Movement", 1) { $0.mode == "movement" }
        let first = try XCTUnwrap(moving(1))
        XCTAssertFalse(message("Gekürzt, damit es nicht zu schnell wird").exists)
        drag(from: (first.end.cx, 0.6), to: (0.05, 0.6))
        words("Gekürzt, damit es nicht zu schnell wird")
        kept("the stored end", 1) { $0.start == first.start && $0.end.cx < 0.2 }
        picture("bewegung-zu-schnell")

        // In a corner while it is small, and then larger.
        tap("Shot 2")
        mode.tap()
        kept("the other Movement", 2) { $0.mode == "movement" }
        XCTAssertFalse(message("Zieh Start und Ende dorthin, wo du sie haben willst. Mit zwei Fingern änderst du die Größe.").waitForExistence(timeout: 3))
        picture.pinch(withScale: 2.5, velocity: 2)
        kept("the zoom", 2) { $0.zoom > 1.5 }
        drag(from: (0.95, 0.95), to: (0.02, 0.95))
        kept("the edge", 2) { $0.end.cx < 0.15 }
        let corner = try XCTUnwrap(moving(2))
        place(0.95, 0.95).doubleTap()
        words("Am Bildrand gekürzt")
        kept("the same ends", 2) { $0.start == corner.start && $0.end == corner.end && $0.zoom == 1 }
        picture("modus-schwenk-rand-ganz")
        tap("Fertiges Bild zeigen")
        tap("Abspielen")
        sleep(1)
        picture("modus-schwenk-rand-dark")
        tap("Pause")

        // While the video plays, no message covers the text of another app.
        choose("TikTok")
        tap("Shot 2")
        words("Am Bildrand gekürzt")
        tap("Abspielen")
        XCTAssert(message("Am Bildrand gekürzt").waitForNonExistence(timeout: 4) && app.buttons["Pause"].exists)
        picture("bewegung-spielt-mit-oberflaeche")
        tap("Pause")
        words("Am Bildrand gekürzt")
        choose("Aus")

        // A Shot of a few frames.
        tap("Shot 1")
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).tap()
        tap("Shot teilen oder verbinden")
        tap("Hier teilen")
        wait("the split") { (try? starts.count) == 3 }
        kept("the second part goes the same way", 2) { [first] in $0.mode == "movement" && $0.start == first.start }
        tap("Shot 1")
        words("Dieser Shot ist zu kurz für eine Bewegung")
        XCTAssert(mode.isSelected && start.exists)
        picture("bewegung-zu-kurz")
    }

    private func message(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", words)).firstMatch
    }

    // MARK: Every screen, for a look next to the mockups

    func testScreens() throws {
        let video = TestVideo(scenes: [150, 200, 150], size: CGSize(width: 1920, height: 1080), pictures: [0: .film("k09"), 1: .film("schnitt-a"), 2: .film("k01")])
        let file = try self.video(video, named: "Grachtenfilm_final.mov")
        launch(file: file)
        importVideo()
        overview(3)
        for look in Look.allCases {
            launch(file: file, look: look)
            text("Deine Videos")
            app.cells.buttons.firstMatch.tap()
            tap("Shot 2")
            XCTAssert(picture.waitForExistence(timeout: 20))
            mode.tap()
            words("Zieh Start und Ende dorthin, wo du sie haben willst. Mit zwei Fingern änderst du die Größe.", timeout: 60)
            go(to: 0.15)
            pick(start)
            // Without the words about it.
            sleep(3)
            picture("bewegung-start-\(look)")
            go(to: 0.7)
            pick(end)
            sleep(1)
            picture("bewegung-ende-\(look)")
            go(to: 0.45)
            sleep(3)
            picture("bewegung-spielt-\(look)")
            go(to: 0.7)
            pick(end)
            tap("Fertiges Bild zeigen")
            picture.pinch(withScale: 1.1, velocity: 1)
            curve.tap()
            sleep(1)
            picture("bewegung-fertig-\(look)")
            if look == .dark { pictureMeanwhile("bewegung-fertig-beim-ziehen") { hold(movedBy: 40) } }
            undoAll()
        }
    }

    /// The next look begins without a Movement again.
    private func undoAll(line: UInt = #line) {
        let undo = app.buttons["Rückgängig"]
        for _ in 0 ..< 12 where !hasFailed && undo.isEnabled { undo.tap() }
        wait("undo of everything", timeout: 5, line: line) { !undo.isEnabled && !mode.isSelected }
    }

    /// Tall, and nearly as high as it is wide.
    func testOtherSources() throws {
        for (name, size, target) in [("bewegung-hochkant", CGSize(width: 360, height: 640), "1:1"), ("bewegung-opengate", CGSize(width: 1080, height: 720), "9:16")] {
            launch(file: try video(TestVideo(scenes: [100, 60], size: size), named: name + ".mov"))
            tap(target)
            importVideo()
            overview(2)
            tap("Shot 1")
            XCTAssert(picture.waitForExistence(timeout: 20))
            mode.tap()
            XCTAssert(end.waitForExistence(timeout: 10))
            sleep(3)
            picture(name)
            pick(end)
        }
    }

    private func audit() throws {
        guard !hasFailed else { return }
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait])
    }
}
