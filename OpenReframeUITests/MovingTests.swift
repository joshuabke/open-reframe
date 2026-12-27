// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// Moving in the overview: all Shots together in their pictures, and one after the other in the whole picture.
final class MovingTests: EditorCase {
    private var counts: URL { folder.appending(path: "counts.json") }

    private func open(_ scenes: [Int]) throws {
        launch(file: try video(TestVideo(scenes: scenes)))
        importVideo()
        overview(scenes.count)
    }

    func testAllShots() throws {
        try open([60, 60, 60])
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 20))
        drag(-120)
        saved("the drag of one") { $0[1].cx > 0.55 && $0[1].isChangedByHand }
        let own = try placed[1]
        tap("Alle Shots")
        startMoving()
        XCTAssertFalse(app.buttons["Export"].exists || app.buttons["Von vorn ansehen"].exists)
        XCTAssertEqual(tile(2).value as? String, "2,4 Sekunden, einzeln geändert, bleibt")
        XCTAssertEqual(tile(1).value as? String, "2,4 Sekunden")

        // The picture follows the finger by as many points as that one goes. What is changed alone stays.
        let width = tile(3).frame.width
        push(tile(3), -30)
        saved("all Shots") { $0[0].cx > 0.55 }
        XCTAssertEqual(try placed[0].cx, 0.5 + 30 / width * 81 / 256, accuracy: 0.01)
        XCTAssertEqual(try placed.map(\.isChangedByHand), [false, true, false])
        XCTAssertEqual(try placed[2], try placed[0])
        XCTAssertEqual(try placed[1], own)

        // The Shot under the finger stays, and the others move all the same. It is one step.
        let before = try placed
        push(tile(2), 20)
        saved("a drag on the one that stays") { $0[0].cx < before[0].cx - 0.03 && $0[2] == $0[0] && $0[1] == own }
        tap("Rückgängig")
        saved("undo") { $0 == before }

        app.scrollViews.firstMatch.pinch(withScale: 2, velocity: 2)
        saved("the zoom") { $0[0].zoom > 1.3 && $0[2].zoom == $0[0].zoom && $0[1] == own }
        // Now there is room above and below.
        let zoomed = try placed
        push(tile(1), 0, -20)
        saved("up") { $0[0].cy > 0.53 && $0[2] == $0[0] && $0[1] == own }
        tap("Rückgängig")
        saved("undo of up") { $0 == zoomed }
        tap("Rückgängig")
        saved("undo of the zoom") { $0 == before }

        stopMoving()
        tap("Shot 3")
        XCTAssert(picture.waitForExistence(timeout: 10))
        XCTAssert(app.buttons["Shot 3"].isSelected)
    }

    func testOneAfterTheOther() throws {
        try open([60, 60, 60])
        startMoving()
        tap("Einzeln")
        XCTAssert(oneMoving.waitForExistence(timeout: 10))
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 1")
        XCTAssert(app.buttons["Shot 1"].isSelected)

        // The frame follows the finger.
        push(oneMoving, 60)
        saved("the first") { $0[0].cx > 0.6 }
        XCTAssertEqual(try placed[0].cx, 0.5 + 60 / oneMoving.frame.width, accuracy: 0.01)
        XCTAssertEqual(try placed.map(\.isChangedByHand), [true, false, false])
        let first = try placed[0]

        // Nobody has picked that one, not even by moving it: elsewhere nothing is picked, and the first tap is for the tapped one alone.
        tap("Ähnliche")
        XCTAssertFalse(app.buttons["Shot 1"].isSelected)
        tap("Einzeln")
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 1")
        tap("Rückgängig")
        saved("undo of the suggested one") { $0[0].cx == 0.5 }
        tap("Wiederholen")
        saved("redo of the suggested one") { $0[0] == first }
        tap("Shot 3")
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 3")
        // From then on taps add up.
        tap("Shot 1")
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 1 und 1 weiteren")
        tap("Shot 1")
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 3")
        XCTAssert(app.buttons["Shot 3"].isSelected && !app.buttons["Shot 1"].isSelected)
        XCTAssertEqual(try placed[2].cx, 0.5)
        oneMoving.pinch(withScale: 2, velocity: 2)
        saved("the zoom") { $0[2].zoom > 1.3 && $0[0] == first && $0[1].zoom == 1 }
        push(oneMoving, 0, 25)
        saved("down") { $0[2].cy > 0.55 }
        oneMoving.doubleTap()
        saved("the zoom back by two taps") { $0[2].zoom == 1 }

        for _ in 0 ..< 3 { tap("Rückgängig") }
        saved("undo") { $0[2].cx == 0.5 && $0[2].zoom == 1 && !$0[2].isChangedByHand && $0[0] == first }
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 3")
        tap("Rückgängig")
        saved("undo of the first") { $0[0].cx == 0.5 }
        // What is picked stays picked.
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 3")
        XCTAssertFalse(app.buttons["Rückgängig"].isEnabled)

        // Every Shot by hand, in one step: there is nothing left for all.
        tap("Shot 1")
        tap("Shot 2")
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 2 und 2 weiteren")
        push(oneMoving, 40)
        saved("all three") { $0.allSatisfy { $0.cx > 0.55 && $0.isChangedByHand } }
        let own = try placed
        tap("Alle")
        push(tile(1), -30, isStep: false)
        words("Du hast jeden Shot einzeln geändert.")
        XCTAssertEqual(try placed, own)
    }

    /// What is picked, in one step: all but those that were changed alone, or the one.
    func testBackToTheCentre() throws {
        try open([60, 60, 60])
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 20))
        drag(-120)
        saved("the drag of one") { $0[1].cx > 0.55 }
        let own = try placed[1], centre = Placed(cx: 0.5, zoom: 1, isChangedByHand: false)
        tap("Alle Shots")
        startMoving()
        let reset = app.buttons["Zurücksetzen"]
        XCTAssert(reset.exists && !reset.isEnabled)
        push(tile(3), -30)
        app.scrollViews.firstMatch.pinch(withScale: 2, velocity: 2)
        saved("all Shots") { $0[0].cx > 0.52 && $0[0].zoom > 1.3 && $0[2] == $0[0] }
        let moved = try placed
        reset.tap()
        saved("all in the centre") { $0 == [centre, own, centre] }
        text("2 Shots zurückgesetzt")
        XCTAssertFalse(reset.isEnabled)
        tap("Rückgängig")
        saved("undo") { $0 == moved }

        tap("Einzeln")
        XCTAssert(oneMoving.waitForExistence(timeout: 10))
        // The one the editor has shown.
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 2")
        reset.tap()
        saved("the one in the centre") { $0 == [moved[0], centre, moved[2]] }
        XCTAssertFalse(reset.isEnabled)
        tap("Rückgängig")
        saved("undo of the one") { $0 == moved }
        // A tap on the suggested one means it.
        tap("Shot 2")
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 2")
        tap("Shot 3")
        XCTAssertEqual(oneMoving.label, "Ausschnitt von Shot 3 und 1 weiteren")

        // The narrowest screen, in large text too.
        for look in [Look.dark, .large] {
            launch(look: look, width: 320)
            openFirstProject()
            XCTAssert(app.buttons["Shot 1"].waitForExistence(timeout: 20))
            startMoving()
            XCTAssert(reset.isHittable && reset.frame.width >= 44 && !reset.frame.intersects(allMoving.frame))
            sleep(1)
            picture("verschieben-alle-320-\(look)")
            tap("Einzeln")
            XCTAssert(oneMoving.waitForExistence(timeout: 10))
            XCTAssert(reset.isHittable)
            // The list above gives way: nothing runs over the edge of its row.
            XCTAssertLessThanOrEqual(reset.frame.maxY, oneMoving.frame.minY - 5)
            sleep(1)
            picture("verschieben-einzeln-320-\(look)")
            stopMoving()
        }
    }

    /// Up and down scrolls as long as the pictures have no room there. A drag draws only the pictures that are seen, and
    /// loads none of them again.
    func testManyShots() throws {
        try open([300, 300])
        app.terminate()
        let file = try XCTUnwrap(projectFolder).appending(path: "project.json")
        var project = try project()
        let shot = try shots[0]
        project["shots"] = (0 ..< 150).map { shot.merging(["start": $0 * 4, "end": $0 * 4 + 4]) { $1 } }
        try JSONSerialization.data(withJSONObject: project).write(to: file)
        app.launchEnvironment["REFRAME_COUNTS"] = counts.path(percentEncoded: false)
        app.launch()
        openFirstProject()
        ready(150)
        startMoving()
        let pictures = try XCTUnwrap(projectFolder).appending(path: "thumbs").path(percentEncoded: false)
        wait("a picture of every Shot", timeout: 180) { ((try? FileManager.default.contentsOfDirectory(atPath: pictures).count) ?? 0) >= 150 }
        sleep(3)

        let top = tile(6).frame.minY
        push(tile(6), 3, -150, isStep: false)
        XCTAssertLessThan(tile(6).frame.minY, top - 80)
        push(tile(6), 3, 200, isStep: false)
        XCTAssertEqual(tile(6).frame.minY, top, accuracy: 2)
        XCTAssert(try placed.allSatisfy { $0.cx == 0.5 && $0.cy == 0.5 })

        push(tile(6), 20)
        saved("a drag") { $0.allSatisfy { $0.cx < 0.47 } }
        let before = try count()
        push(tile(6), -30)
        saved("a drag back") { $0.allSatisfy { $0.cx > 0.5 } }
        let after = try count()
        let steps = after["steps", default: 0] - before["steps", default: 0]
        XCTAssertGreaterThan(steps, 0)
        XCTAssertEqual(after["pictures"], before["pictures"])
        XCTAssertLessThan(after["tiles", default: 0] - before["tiles", default: 0], 40 * (steps + 1))

        // With a zoom the same finger moves the pictures and not the list.
        app.scrollViews.firstMatch.pinch(withScale: 2, velocity: 2)
        saved("the zoom") { $0.allSatisfy { $0.zoom > 1.3 } }
        push(tile(6), 0, -30)
        saved("up") { $0.allSatisfy { $0.cy > 0.52 } }
        XCTAssertEqual(tile(6).frame.minY, top, accuracy: 2)

        // So many Cuts are not shown on the bar.
        stopMoving()
        tap("Shot 6")
        XCTAssert(picture.waitForExistence(timeout: 10))
        app.buttons["bar-switch"].tap()
        sleep(1)
        picture("editor-ganzes-video-150")
    }

    private func count() throws -> [String: Int] { try JSONDecoder().decode([String: Int].self, from: Data(contentsOf: counts)) }

    func testAccessibility() throws {
        try open([60, 60])
        startMoving()
        let audit = { try self.app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) }
        XCTAssertEqual(allMoving.label, "Ausschnitt aller Shots")
        XCTAssertEqual(allMoving.value as? String, "Zoom 1,0×")
        try audit()
        tap("Einzeln")
        XCTAssertEqual(oneMoving.value as? String, "Zoom 1,0×, Mitte bei 50\u{a0}% von links und 50\u{a0}% von oben")
        try audit()
    }

    /// The whole picture of a tall video leaves room for the others.
    func testOtherSources() throws {
        for (name, size, target) in [("hochkant", CGSize(width: 360, height: 640), "1:1"), ("opengate", CGSize(width: 1080, height: 720), "9:16")] {
            launch(file: try video(TestVideo(scenes: [60, 60, 60, 60, 60], size: size), named: name + ".mov"))
            tap(target)
            importVideo()
            overview(5)
            startMoving()
            tap("Einzeln")
            tap("Shot 2")
            sleep(1)
            picture("verschieben-einzeln-\(name)")
            app.terminate()
        }
    }
}
