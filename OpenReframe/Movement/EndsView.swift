// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The two boxes of a Movement on the whole picture, and the Crop of the frame that is seen. The start is green and the end
/// red and dashed. The one that is picked is pale, so that nothing lies over what the user looks at. It takes no fingers:
/// `PictureView` does.
final class EndsView: UIView {
    /// Where they are now. Nil while there are none.
    private(set) var boxes: MovementBoxes?

    private let dark = CAShapeLayer()
    private let now = CALayer()
    private let frames = (start: CAShapeLayer(), end: CAShapeLayer())
    private let edges = (start: CAShapeLayer(), end: CAShapeLayer())
    private let grips = (start: Grip(.start), end: Grip(.end))
    private let tags = (start: Tag("Start", .start, corner: .layerMaxXMaxYCorner), end: Tag("Ende", .end, corner: .layerMinXMinYCorner))

    init() {
        super.init(frame: .zero)
        (isUserInteractionEnabled, isHidden, accessibilityElementsHidden) = (false, true, true)
        dark.fillRule = .evenOdd
        dark.fillColor = UIColor(.stage.opacity(0.62)).cgColor
        (now.borderWidth, now.borderColor) = (1, UIColor(.frame.opacity(0.6)).cgColor)
        now.backgroundColor = UIColor(.frame.opacity(0.1)).cgColor
        for (shape, color, width) in [
            (edges.start, Color.stage.opacity(0.45), 4.0), (edges.end, .stage.opacity(0.45), 4),
            (frames.start, Framing.End.start.colour, 2), (frames.end, Framing.End.end.colour, 2),
        ] {
            (shape.fillColor, shape.strokeColor, shape.lineWidth) = (nil, UIColor(color).cgColor, width)
        }
        frames.end.lineDashPattern = [6, 4]
        for part in [dark, now, edges.start, edges.end, frames.start, frames.end] { layer.addSublayer(part) }
        for part in [tags.start, tags.end, grips.start, grips.end] { addSubview(part) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not from a file") }

    /// - Parameter picture: where the whole picture lies.
    func show(_ ends: (start: Crop, end: Crop), _ crop: Crop, picked: Framing.End?, on picture: CGRect) {
        let boxes = MovementBoxes(ends, on: picture)
        (self.boxes, isHidden) = (boxes, false)
        let outside = CGMutablePath()
        outside.addRect(picture)
        outside.addPath(CGPath(rect: boxes.start, transform: nil).union(CGPath(rect: boxes.end, transform: nil)))
        dark.path = outside
        // It lies on the picked box, which would not be pale any more.
        (now.frame, now.isHidden) = (crop.place(on: picture), picked != nil)
        for (box, frame, edge, isPicked) in [(boxes.start, frames.start, edges.start, picked == .start), (boxes.end, frames.end, edges.end, picked == .end)] {
            // The line lies inside the box, as in the mockup.
            let path = CGPath(rect: box.insetBy(dx: 1, dy: 1), transform: nil)
            (frame.path, edge.path) = (path, path)
            (frame.opacity, edge.isHidden) = (isPicked ? 0.3 : 1, isPicked)
        }
        (grips.start.alpha, grips.end.alpha) = (picked == .start ? 0.45 : 1, picked == .end ? 0.45 : 1)
        (grips.start.center, grips.end.center) = (boxes.startGrip, boxes.endGrip)
        tags.start.show(in: boxes.start, isPicked: picked == .start)
        tags.end.show(in: boxes.end, isPicked: picked == .end)
        // The one that is moved lies on top.
        if picked != nil { bringSubviewToFront(picked == .start ? grips.start : grips.end) }
    }

    func hide() { (boxes, isHidden) = (nil, true) }

    private final class Grip: UIView {
        init(_ end: Framing.End) {
            super.init(frame: CGRect(x: 0, y: 0, width: 34, height: 34))
            backgroundColor = UIColor(.onFrame.opacity(0.62))
            (layer.cornerRadius, layer.borderWidth, layer.borderColor) = (17, 1.5, UIColor(end.colour).cgColor)
            let icon = UIImageView(image: UIImage(resource: .iconMove))
            (icon.frame, icon.tintColor) = (bounds.insetBy(dx: 7, dy: 7), UIColor(.frame))
            addSubview(icon)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not from a file") }
    }

    /// In a corner of its box. One that is too narrow gets smaller words.
    private final class Tag: UIView {
        private let words = UILabel()
        private let colour: UIColor
        private let corner: CACornerMask

        init(_ name: String, _ end: Framing.End, corner: CACornerMask) {
            (colour, self.corner) = (UIColor(end.colour), corner)
            super.init(frame: .zero)
            (words.text, words.textAlignment, words.adjustsFontSizeToFitWidth, words.minimumScaleFactor) = (name, .center, true, 0.5)
            (layer.cornerRadius, layer.maskedCorners) = (7, corner)
            addSubview(words)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not from a file") }

        func show(in box: CGRect, isPicked: Bool) {
            let size = DynamicTypeSize(traitCollection.preferredContentSizeCategory) ?? .large
            words.font = Lettering.pictureTag.uiFont(for: min(size, .xxLarge))
            words.textColor = isPicked ? UIColor(.onFrame) : colour
            backgroundColor = isPicked ? colour : UIColor(.stage.opacity(0.72))
            let wish = words.intrinsicContentSize
            let (width, height) = (min(wish.width.rounded(.up) + 14, box.width), min(max(22, wish.height + 6), box.height))
            frame = corner == .layerMaxXMaxYCorner
                ? CGRect(x: box.minX, y: box.minY, width: width, height: height)
                : CGRect(x: box.maxX - width, y: box.maxY - height, width: width, height: height)
            words.frame = bounds.insetBy(dx: min(7, width / 6), dy: 0)
        }
    }
}
