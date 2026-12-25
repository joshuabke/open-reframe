// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// What the tests of the editor share: fingers on the picture, and what they have done on the disk.
class EditorCase: AppCase {
    var picture: XCUIElement { app.descendants(matching: .any)["picture"].firstMatch }
    var position: XCUIElement { app.descendants(matching: .any)["position"].firstMatch }

    func drag(_ x: CGFloat, _ y: CGFloat = 0) {
        guard !hasFailed else { return }
        let start = picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: x, dy: y)), withVelocity: .default, thenHoldForDuration: 0.1)
    }

    struct Placed: Equatable {
        var cx: Double
        var zoom: Double
        var isChangedByHand: Bool
    }

    /// Of every Shot, as it is on the disk.
    var placed: [Placed] {
        get throws {
            try shots.map { shot in
                let framing = try XCTUnwrap((shot["framings"] as? [String: Any])?["manual"] as? [String: Any])
                let start = try XCTUnwrap((framing["path"] as? [String: Any])?["start"] as? [String: Any])
                return Placed(cx: try XCTUnwrap(start["cx"] as? Double), zoom: try XCTUnwrap(framing["zoom"] as? Double), isChangedByHand: shot["changedByHand"] as? Bool ?? false)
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
