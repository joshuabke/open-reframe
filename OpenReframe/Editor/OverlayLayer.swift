// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import UIKit

/// The interface of another app over the picture. As a layer it is out of the way of the fingers and of VoiceOver, and
/// text does not grow in it, as it lies over the film like that. It is drawn once for each app and size and then only
/// stays where it is while the video plays.
@MainActor
final class OverlayLayer {
    let layer = CALayer()
    private var drawn: Drawing?

    /// - Parameter picture: where the finished picture is.
    func show(_ overlay: AppOverlay?, over picture: CGRect, scale: CGFloat) {
        layer.isHidden = overlay == nil
        guard let overlay else { return }
        layer.frame = picture
        let drawing = Drawing(overlay: overlay, size: picture.size, scale: scale)
        guard drawing != drawn else { return }
        drawn = drawing
        layer.contentsScale = scale
        layer.contents = drawing.image().cgImage
        #if DEBUG
        TestHooks.count("overlays")
        TestHooks.saveCounts()
        #endif
    }

    /// The same for a picture that stands still.
    static func image(of overlay: AppOverlay, size: CGSize, scale: CGFloat) -> UIImage { Drawing(overlay: overlay, size: size, scale: scale).image() }

    private struct Drawing: Equatable {
        let overlay: AppOverlay
        let size: CGSize
        let scale: CGFloat

        func image() -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            (format.scale, format.preferredRange) = (scale, .standard)
            return UIGraphicsImageRenderer(size: size, format: format).image { context in
                let canvas = context.cgContext
                shade(canvas)
                canvas.scaleBy(x: size.width / AppOverlay.width, y: size.height / AppOverlay.height)
                canvas.setShadow(offset: .zero, blur: 4, color: UIColor(.stage.opacity(0.45)).cgColor)
                for part in overlay.parts { draw(part, on: canvas) }
            }
        }

        /// All of these apps darken the lower part, so that their text can be read.
        private func shade(_ canvas: CGContext) {
            let colours = [UIColor(.stage.opacity(0)).cgColor, UIColor(.stage.opacity(0.42)).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: nil, colors: colours, locations: nil) else { return }
            canvas.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height * 0.68), end: CGPoint(x: 0, y: size.height), options: [])
        }

        private func draw(_ part: AppOverlay.Part, on canvas: CGContext) {
            switch part {
            case .symbol(let symbol, let x, let y, let size):
                UIImage(resource: symbol.image).withTintColor(UIColor(.overPicture)).draw(in: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size))
            case .text(let words, let x, let y, let size, let isBold, let isCentred, let tone):
                let text = NSAttributedString(string: words, attributes: [
                    .font: Lettering(size: size, weight: isBold ? 600 : 400).fixedFont, .foregroundColor: tone.colour,
                ])
                let space = text.size()
                canvas.saveGState()
                defer { canvas.restoreGState() }
                // Dark text is on something light, where a shadow only blurs it.
                if tone == .dark { canvas.setShadow(offset: .zero, blur: 0, color: nil) }
                text.draw(at: CGPoint(x: isCentred ? x - space.width / 2 : x, y: y - space.height / 2))
            case .box(let x, let y, let width, let height, let radius, let fill):
                let box = CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
                switch fill {
                case .light, .dark:
                    canvas.setFillColor(UIColor(fill == .light ? .overPicture.opacity(0.85) : .onFrame.opacity(0.6)).cgColor)
                    canvas.addPath(UIBezierPath(roundedRect: box, cornerRadius: radius).cgPath)
                    canvas.fillPath()
                case .line:
                    canvas.setStrokeColor(UIColor(.overPicture).cgColor)
                    canvas.setLineWidth(3)
                    canvas.addPath(UIBezierPath(roundedRect: box, cornerRadius: radius).cgPath)
                    canvas.strokePath()
                }
            }
        }
    }
}

extension AppOverlay.Tone {
    fileprivate var colour: UIColor {
        switch self {
        case .white: UIColor(.overPicture)
        case .faint: UIColor(.overPicture.opacity(0.7))
        case .dark: UIColor(.onFrame)
        }
    }
}

extension AppOverlay.Symbol {
    fileprivate var image: ImageResource {
        switch self {
        case .heart: .iconHeart
        case .heartFilled: .iconHeartFilled
        case .bubble: .iconBubble
        case .bubbleFilled: .iconBubbleFilled
        case .note: .iconNote
        case .bookmark: .iconBookmark
        case .share: .iconShareArrow
        case .shareFilled: .iconShareArrowFilled
        case .plane: .iconPlane
        case .repost: .iconRepost
        case .remix: .iconRemix
        case .thumb: .iconThumb
        case .dots: .iconMore
        case .dotsUpright: .iconDotsUpright
        case .plus: .iconPlus
        case .search: .iconSearch
        case .sliders: .iconSliders
        case .person: .iconPerson
        case .home: .iconHome
        case .film: .iconFilm
        case .music: .iconMusic
        }
    }
}
