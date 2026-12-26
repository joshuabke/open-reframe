// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreVideo
import Metal
import QuartzCore

/// A layer that shows pictures of the Proxy with a Crop, drawn by the routine of the export. It draws on its own thread
/// and only the newest wish, so a slow phone leaves out pictures and is never late with one.
@MainActor public final class PreviewScreen {
    public let layer = CAMetalLayer()
    private let painter: Painter
    private var next: Job?
    private var isBusy = false

    private struct Job {
        let picture: PreviewPicture
        let crop: Crop
        let frame: CGRect
        let scale: CGFloat
        let alongside: @MainActor () -> Void
    }

    public init(_ film: PreviewFilm) throws {
        let drawing = try PictureDrawing(forScreen: film.facts)
        layer.device = drawing.device
        layer.pixelFormat = .bgra8Unorm
        // The drawing writes into it without a render pass.
        layer.framebufferOnly = false
        // The picture appears together with everything else that changes on the screen.
        layer.presentsWithTransaction = true
        layer.colorspace = drawing.tags.colorSpace
        if drawing.tags.isHDR {
            // The numbers stay those of the film. The system knows the curve from the colour space and fits the light to the
            // screen, as in its own player. White on paper is as bright as the white of the interface, and light shines above.
            layer.pixelFormat = .bgr10a2Unorm
            layer.wantsExtendedDynamicRangeContent = true
            // 10,000 cd/m² is the end of PQ. On which display a film was made its Proxy does not say, and neither does the export.
            layer.edrMetadata = drawing.tags.isPQ ? .hdr10(displayInfo: nil, contentInfo: nil, opticalOutputScale: 10000) : .hlg
        }
        layer.isOpaque = true
        painter = Painter(drawing)
    }

    /// - Parameter crop: what is seen of the picture. It fills the layer.
    /// - Parameter frame: where the layer is from this picture on.
    /// - Parameter scale: pixels to a point.
    /// - Parameter alongside: changes of other layers that have to be seen together with this picture. Not called if
    ///   a newer picture took its place.
    public func show(_ picture: PreviewPicture, _ crop: Crop, in frame: CGRect, scale: CGFloat, alongside: @escaping @MainActor () -> Void = {}) {
        guard frame.width * scale >= 1, frame.height * scale >= 1 else { return }
        next = Job(picture: picture, crop: crop, frame: frame, scale: scale, alongside: alongside)
        begin()
    }

    private func begin() {
        guard !isBusy, let job = next else { return }
        (next, isBusy) = (nil, true)
        let size = CGSize(width: (job.frame.width * job.scale).rounded(), height: (job.frame.height * job.scale).rounded())
        if layer.drawableSize != size { layer.drawableSize = size }
        painter.paint(job.picture, job.crop, on: layer) { [weak self] drawable in
            guard let self else { return }
            isBusy = false
            if let drawable {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.frame = job.frame
                drawable.present()
                job.alongside()
                CATransaction.commit()
            }
            begin()
        }
    }
}

/// Everything in it happens on one queue.
private final class Painter: @unchecked Sendable {
    private let drawing: PictureDrawing
    private let queue = DispatchQueue(label: "PreviewScreen", qos: .userInteractive)

    init(_ drawing: PictureDrawing) { self.drawing = drawing }

    /// Metal lets every thread use a layer and what it gives out.
    private struct Shared<Value>: @unchecked Sendable { let value: Value }

    /// - Parameter done: gets nothing if there is no room to draw into or the GPU refuses, as in the background.
    func paint(_ picture: PreviewPicture, _ crop: Crop, on layer: CAMetalLayer, done: @escaping @MainActor (sending (any CAMetalDrawable)?) -> Void) {
        let layer = Shared(value: layer)
        queue.async { [self] in
            var result: (any CAMetalDrawable)?
            autoreleasepool {
                guard let drawable = layer.value.nextDrawable() else { return }
                do {
                    try drawing.draw(picture.buffer, crop, onto: drawable.texture)
                    result = drawable
                } catch {
                    previewLogger.error("not drawn: \(error.logText, privacy: .public)")
                }
            }
            let drawn = Shared(value: result)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(drawn.value) } }
        }
    }
}
