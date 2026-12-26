// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The picture of the editor and the fingers on it. It draws only when there is another picture, another Crop or another
/// size.
struct PictureView: UIViewRepresentable {
    let editing: Editing
    // Everything the picture depends on, so that SwiftUI calls `updateUIView` when it changes.
    let project: Project
    let look: Editing.Look
    let overlay: AppOverlay?
    let isDragging: Bool
    let isMovement: Bool
    let end: Framing.End?

    func makeUIView(context: Context) -> Stage { Stage(editing) }

    func updateUIView(_ stage: Stage, context: Context) { stage.draw() }

    final class Stage: UIView {
        private let editing: Editing
        private let corner = UIView()
        private let overlay = OverlayLayer()
        private let frameOfAll = CropFrame(lineWidth: 2, dimming: 0.62)
        private let ends = EndsView()
        private let frameInCorner = CropFrame(lineWidth: 1.5, dimming: 0.6)
        private var link: CADisplayLink?
        private var fingers = Fingers()
        /// Of the picture, in points.
        private var place = CGRect.zero
        /// The end of a Movement the first finger came down on.
        private var held: Framing.End?

        init(_ editing: Editing) {
            self.editing = editing
            super.init(frame: .zero)
            isMultipleTouchEnabled = true
            clipsToBounds = true
            layer.addSublayer(editing.screens.large.layer)
            layer.addSublayer(frameOfAll)
            layer.addSublayer(overlay.layer)
            addSubview(ends)
            corner.layer.addSublayer(editing.screens.small.layer)
            corner.layer.addSublayer(frameInCorner)
            (corner.alpha, corner.clipsToBounds, corner.isUserInteractionEnabled) = (0, true, false)
            (corner.layer.cornerRadius, corner.layer.borderWidth) = (7, 1)
            corner.layer.borderColor = UIColor(.frame.opacity(0.4)).cgColor
            addSubview(corner)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not from a file") }

        // MARK: Pictures

        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.invalidate()
            link = nil
            guard window != nil else { return }
            // Nothing is left of the fingers on the view before.
            editing.endDragging()
            let link = CADisplayLink(target: Target(self), selector: #selector(Target.tick))
            link.add(to: .main, forMode: .common)
            self.link = link
            editing.player.onWork = { [weak self] in self?.link?.isPaused = false }
        }

        /// A display link keeps its target, and that must not be the view.
        private final class Target {
            private weak var stage: Stage?
            init(_ stage: Stage) { self.stage = stage }
            @MainActor @objc func tick(_ link: CADisplayLink) { stage?.tick(link) }
        }

        private func tick(_ link: CADisplayLink) {
            if editing.takePicture(at: link.targetTimestamp) { draw() }
            // Nothing to do until the player calls again.
            link.isPaused = !editing.player.isWorking
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            draw()
        }

        /// The Crop is always that of the frame the picture belongs to.
        func draw() {
            guard let picture = editing.picture, bounds.width > 0, bounds.height > 0 else { return }
            let project = editing.project.project
            let (crop, all, isWhole) = (project.crop(at: picture.frame), Crop(cx: 0.5, cy: 0.5, w: 1, h: 1), editing.look == .whole)
            let shown = editing.shownOverlay
            // The bar must not lie on the text of the other app.
            let space = shown == nil ? bounds : bounds.divided(atDistance: PlayBar.height, from: .maxYEdge).remainder
            let place = fitted(isWhole ? project.source.aspectRatio : project.targetRatio.value, in: space, isRaised: isWhole)
            self.place = place
            let shot = project.shots.index(at: picture.frame).map { project.shots[$0] }
            let movement = editing.isMovementOpen && shot?.mode == .movement ? shot?.ends(with: project.formula) : nil
            let scale = traitCollection.displayScale
            editing.screens.large.show(picture, isWhole ? all : crop, in: place, scale: scale) { [frameOfAll, overlay, ends, end = editing.end] in
                overlay.show(shown, over: place, scale: scale)
                frameOfAll.isHidden = isWhole && movement != nil
                if isWhole { frameOfAll.show(crop, of: place) } else { frameOfAll.show(place) }
                if isWhole, let movement { ends.show(movement, crop, picked: end, on: place) } else { ends.hide() }
            }

            let showsCorner = editing.isDragging && !isWhole
            if showsCorner {
                let ratio = project.source.aspectRatio
                let size = ratio > 1 ? CGSize(width: 116, height: 116 / ratio) : CGSize(width: 150 * ratio, height: 150)
                corner.frame = CGRect(x: bounds.width - 10 - size.width, y: 10, width: size.width, height: size.height)
                let place = CGRect(origin: .zero, size: size)
                editing.screens.small.show(picture, all, in: place, scale: scale) { [frameInCorner] in
                    frameInCorner.show(crop, of: place, ends: movement)
                }
            }
            guard corner.alpha != (showsCorner ? 1 : 0) else { return }
            UIView.animate(withDuration: 0.15) { self.corner.alpha = showsCorner ? 1 : 0 }
        }

        /// As large as possible, on whole pixels.
        /// - Parameter isRaised: above the middle, because the buttons lie below it. On a tall screen not right at the top.
        private func fitted(_ ratio: Double, in space: CGRect, isRaised: Bool) -> CGRect {
            let (width, scale) = (min(space.width, space.height * ratio), traitCollection.displayScale)
            let round = { (length: CGFloat) in (length * scale).rounded() / scale }
            let size = CGSize(width: round(width), height: round(width / ratio))
            let up = isRaised ? min(space.height - size.height, 240) / 2 : 0
            return CGRect(x: round(space.midX - size.width / 2), y: round(space.midY - size.height / 2 - up), width: size.width, height: size.height)
        }

        // MARK: Fingers

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                if !fingers.isDown { held = ends.boxes?.end(at: touch.location(in: self)) }
                fingers.down(touch.hash, at: point(touch), time: touch.timestamp)
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            // Two fingers in one event are one step.
            let ways = touches.compactMap { fingers.move($0.hash, to: point($0)) }
            if let way = ways.last { editing.drag(way, isZooming: fingers.isZooming, over: place.size, on: held) }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                switch fingers.up(touch.hash, time: touch.timestamp) {
                case .ofGesture: editing.endDragging()
                case .tapped: editing.tapped(on: held)
                case .tappedTwice: editing.resetZoom()
                case nil: break
                }
            }
        }

        /// By a call, for example. What was done until then stays, as one step.
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches { _ = fingers.up(touch.hash, time: touch.timestamp) }
            editing.endDragging()
        }

        private func point(_ touch: UITouch) -> Fingers.Point {
            // Of the window: the view may move under the finger.
            let place = touch.location(in: nil)
            return Fingers.Point(x: place.x, y: place.y)
        }
    }
}

/// The frame around the Crop, with everything outside of it darkened. In the Finished View only a thin line at the edge.
private final class CropFrame: CALayer {
    private let dark = CAShapeLayer()
    private let line = CALayer()
    private let outline = CALayer()
    /// Of a Movement.
    private let ends = (start: CAShapeLayer(), end: CAShapeLayer())
    private let lineWidth: CGFloat

    init(lineWidth: CGFloat, dimming: Double) {
        self.lineWidth = lineWidth
        super.init()
        dark.fillRule = .evenOdd
        dark.fillColor = UIColor(.stage.opacity(dimming)).cgColor
        (outline.borderWidth, outline.borderColor) = (1, UIColor(.stage.opacity(0.45)).cgColor)
        for (layer, end) in [(ends.start, Framing.End.start), (ends.end, .end)] {
            (layer.fillColor, layer.strokeColor, layer.lineWidth) = (nil, UIColor(end.colour).cgColor, 1)
        }
        ends.end.lineDashPattern = [4, 3]
        for part in [dark, ends.start, ends.end, outline, line] { addSublayer(part) }
    }

    override init(layer: Any) {
        lineWidth = 0
        super.init(layer: layer)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not from a file") }

    func show(_ crop: Crop, of picture: CGRect, ends: (start: Crop, end: Crop)? = nil) {
        let hole = crop.place(on: picture)
        self.ends.start.path = ends.map { CGPath(rect: $0.start.place(on: picture), transform: nil) }
        self.ends.end.path = ends.map { CGPath(rect: $0.end.place(on: picture), transform: nil) }
        let path = CGMutablePath()
        path.addRects([picture, hole])
        dark.path = path
        (dark.isHidden, outline.isHidden) = (false, false)
        outline.frame = hole.insetBy(dx: -1, dy: -1)
        (line.frame, line.borderWidth, line.borderColor) = (hole, lineWidth, UIColor(.frame).cgColor)
    }

    func show(_ picture: CGRect) {
        (dark.isHidden, outline.isHidden) = (true, true)
        (line.frame, line.borderWidth, line.borderColor) = (picture, 1, UIColor(.frame.opacity(0.26)).cgColor)
    }
}
