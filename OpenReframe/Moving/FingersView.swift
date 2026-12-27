// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// Takes the fingers for `Moving`, on one large picture or on top of a list of pictures. There it leaves a finger to the
/// list if that one only wants to scroll, and to the Shots below where `Moving` does not take it.
struct FingersView: UIViewRepresentable {
    let moving: Moving
    let isOnList: Bool

    func makeUIView(context: Context) -> UIView {
        let view = FingersPlace()
        view.moving = isOnList ? moving : nil
        view.isMultipleTouchEnabled = true
        view.addGestureRecognizer(FingersRecognizer(moving, isOnList: isOnList))
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

private final class FingersPlace: UIView {
    /// Only on top of a list.
    weak var moving: Moving?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) && moving?.takes(point) != false
    }
}

private final class FingersRecognizer: UIGestureRecognizer {
    private let moving: Moving
    private let isOnList: Bool
    private var fingers = Fingers()

    init(_ moving: Moving, isOnList: Bool) {
        (self.moving, self.isOnList) = (moving, isOnList)
        super.init(target: nil, action: nil)
    }

    /// The list scrolls only when this one says that the finger is not for the pictures.
    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool {
        isOnList && other is UIPanGestureRecognizer && other.view is UIScrollView
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            if !fingers.isDown { moving.begin(at: isOnList ? touch.location(in: view) : nil) }
            fingers.down(touch.hash, at: point(touch), time: touch.timestamp)
        }
        // Two fingers never scroll.
        if state == .possible, fingers.isActive { state = .began }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        // Two fingers in one event are one step.
        guard let way = touches.compactMap({ fingers.move($0.hash, to: point($0)) }).last else { return }
        if state == .possible {
            if isOnList, moving.leavesToList(way) { return state = .failed }
            state = .began
        } else {
            state = .changed
        }
        moving.drag(way, over: isOnList ? moving.places.size : view?.bounds.size ?? .zero)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            switch fingers.up(touch.hash, time: touch.timestamp) {
            case .tapped where isOnList: moving.tapped(at: touch.location(in: view))
            case .tappedTwice: moving.resetZoom()
            default: break
            }
        }
        if !fingers.isDown { state = state == .possible ? .failed : .ended }
    }

    /// By a call, for example. What was done until then stays, as one step.
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { _ = fingers.up(touch.hash, time: touch.timestamp) }
        if !fingers.isDown { state = state == .possible ? .failed : .cancelled }
    }

    /// After every gesture, also one that was left to the list.
    override func reset() {
        super.reset()
        moving.endDragging()
        // Whoever stops a list that rolls and pushes it on has not tapped twice, so a list knows no taps.
        if isOnList || fingers.isDown { fingers = Fingers() }
    }

    private func point(_ touch: UITouch) -> Fingers.Point {
        // Of the window: the picture may move under the finger.
        let place = touch.location(in: nil)
        return Fingers.Point(x: place.x, y: place.y)
    }
}
