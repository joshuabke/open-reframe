// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// What the tests of the editor share: fingers on the picture, and what they have done on the disk.
class EditorCase: AppCase {
    var picture: XCUIElement { app.descendants(matching: .any)["picture"].firstMatch }
    var position: XCUIElement { app.descendants(matching: .any)["position"].firstMatch }

    /// As soon as the first piece of the search is there.
    func editorOpensByItself(line: UInt = #line) {
        guard !hasFailed else { return }
        XCTAssert(picture.waitForExistence(timeout: Self.firstVideo), "the editor did not open by itself", line: line)
    }

    func drag(_ x: CGFloat, _ y: CGFloat = 0) {
        guard !hasFailed else { return }
        let start = picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        swipe { start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: x, dy: y)), withVelocity: .default, thenHoldForDuration: 0.1) }
    }

    /// The simulator may lose a swipe. Then nothing at all has changed on the disk.
    private func swipe(isStep: Bool = true, _ gesture: () -> Void) {
        let before = try? project() as NSDictionary
        gesture()
        guard isStep, let before, !happens(within: 5, { (try? project() as NSDictionary).map { $0 != before } ?? false }) else { return }
        lost("ziehen")
        gesture()
    }

    /// The screen while the fingers are still down: no bar, and the whole picture in the corner.
    func pictureMeanwhile(_ name: String, _ gesture: () -> Void) {
        let camera = Timer(timeInterval: 2, repeats: false) { _ in MainActor.assumeIsolated { self.picture(name) } }
        RunLoop.main.add(camera, forMode: .common)
        gesture()
        sleep(1)
    }

    func hold(movedBy x: CGFloat) {
        let start = picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: x, dy: 0)), withVelocity: .fast, thenHoldForDuration: 4)
    }

    /// By a swipe.
    /// - Parameter element: something in the sheet.
    func closeSheet(with element: XCUIElement, line: UInt = #line) {
        guard !hasFailed else { return }
        app.swipeDown(velocity: .fast)
        guard !element.waitForNonExistence(timeout: 5) else { return }
        // The simulator once put a whole swipe into 7 ms. That moves nothing. The picture tells when it happens.
        lost("wischen")
        app.swipeDown(velocity: .fast)
        XCTAssert(element.waitForNonExistence(timeout: 5), "the sheet did not close", line: line)
    }

    // MARK: Moving in the overview

    var allMoving: XCUIElement { app.descendants(matching: .any)["moving-all"].firstMatch }
    var oneMoving: XCUIElement { app.descendants(matching: .any)["moving-one"].firstMatch }

    /// In the overview, whether it can be tapped or not.
    func tile(_ number: Int) -> XCUIElement {
        app.scrollViews.firstMatch.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Shot \(number)")).firstMatch
    }

    func startMoving(line: UInt = #line) {
        tap("Verschieben, Alle Shots zusammen", line: line)
        guard !hasFailed else { return }
        XCTAssert(allMoving.waitForExistence(timeout: 10), line: line)
    }

    func stopMoving(line: UInt = #line) { tap("Fertig, Verschieben beenden", line: line) }

    /// From the middle of a tile or a picture, slowly enough that no list rolls on afterwards.
    /// - Parameter isStep: it changes something.
    func push(_ element: XCUIElement, _ x: CGFloat, _ y: CGFloat = 0, isStep: Bool = true) {
        guard !hasFailed else { return }
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        swipe(isStep: isStep) {
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: x, dy: y)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
    }

    struct Placed: Equatable {
        var cx: Double
        var zoom: Double
        var isChangedByHand: Bool
        var cy = 0.5
    }

    /// Of every Shot, as it is on the disk.
    var placed: [Placed] {
        get throws {
            try shots.map { shot in
                let framing = try XCTUnwrap((shot["framings"] as? [String: Any])?["manual"] as? [String: Any])
                let start = try XCTUnwrap((framing["path"] as? [String: Any])?["start"] as? [String: Any])
                return Placed(cx: try XCTUnwrap(start["cx"] as? Double), zoom: try XCTUnwrap(framing["zoom"] as? Double), isChangedByHand: shot["changedByHand"] as? Bool ?? false, cy: try XCTUnwrap(start["cy"] as? Double))
            }
        }
    }

    func saved(_ what: String, line: UInt = #line, _ isRight: ([Placed]) -> Bool) {
        wait(what, timeout: 10, line: line) { (try? placed).map(isRight) ?? false }
    }

    /// Asked only once on a simulator.
    func allowPhotos() {
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if system.alerts.firstMatch.waitForExistence(timeout: 10) { system.alerts.buttons.element(boundBy: system.alerts.buttons.count - 1).tap() }
    }
}
