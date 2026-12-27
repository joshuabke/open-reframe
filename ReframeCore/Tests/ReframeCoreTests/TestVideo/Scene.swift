// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics
import CoreVideo
import Foundation
import ImageIO

/// One Shot of a test video: a still background of its own, things that move in front of it, and what may look like a
/// Cut although it is none.
struct Scene: Sendable {
    /// In pictures.
    var length: Int
    /// Chooses colours and shapes. Two scenes with different looks are a hard Cut.
    var look = 0
    var objects = Objects.slow
    var disturbances: Set<Disturbance> = []
    /// Shown instead of the background. Of the objects only `hands` are drawn in front of it.
    var still: Still?
    /// The camera pans by this share of the picture from one picture to the next, for half a picture at most.
    var pan = 0.0

    /// A picture of the film in the mockups, upright in the displayed video.
    struct Still: Sendable {
        var name: String

        static func file(_ name: String) -> URL {
            URL(filePath: #filePath).appending(path: "../../../../../docs/mockups/iphone-app/img/\(name).jpg").standardized
        }
    }

    enum Objects: Sendable {
        case none
        /// Two discs that drift.
        case slow
        /// Large shapes that cross the picture in a few frames, like hands in front of a still camera.
        case fast
        /// One disc that goes round at the left, always in the same small place.
        case left
        /// One disc that goes through the picture from left to right, once in the length of the scene.
        case across
        /// Two small discs side by side in the left third that shake, like hands on the keys.
        case hands

        /// Where the middle of that disc is, 0 to 1.
        static func across(_ k: Int, of length: Int) -> Double { 0.12 + 0.76 * Double(k) / Double(length - 1) }
    }

    enum Disturbance: Hashable, Sendable {
        /// Brightness jumps up and down from picture to picture.
        case flicker
        case noise
        /// Black at the end of the scene: the fade takes the first number of pictures, the black tail the second.
        case fadeOut(over: Int, black: Int)
        /// So many pictures are nearly white.
        case flash(at: Int, lasting: Int)
        /// So many pictures are black.
        case blackout(at: Int, lasting: Int)
        /// The scene before shines through at the beginning and fades away.
        case dissolve(over: Int)
        /// The camera is thrown around: three quarters of a picture width from picture to picture.
        case pan(at: Int, lasting: Int)
    }
}

/// Draws the pictures of a test video. The same number always gives the same picture.
struct Painter {
    let width: Int
    let height: Int
    let scenes: [Scene]
    let isNumbered: Bool
    /// Of the video. Only stills are turned against it.
    var rotation = 0

    /// On a CI runner this failed now and then, and nobody knows why yet (issue 27). The error says what there was to draw into.
    func draw(_ number: Int, into buffer: CVPixelBuffer) throws {
        let locked = CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let (base, space) = (CVPixelBufferGetBaseAddress(buffer), CGColorSpace(name: CGColorSpace.itur_709))
        // Without an address the context would draw into memory of its own, and the video would be wrong.
        guard let base, let space, let context = CGContext(
            data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            throw TestVideo.Failure(description: """
            cannot draw picture \(number) with \(width)x\(height): lock \(locked), address \(base.map { "\($0)" } ?? "none"), \
            buffer \(CVPixelBufferGetWidth(buffer))x\(CVPixelBufferGetHeight(buffer)) format \(CVPixelBufferGetPixelFormatType(buffer)), \
            \(CVPixelBufferGetBytesPerRow(buffer)) bytes per row, \(CVPixelBufferGetDataSize(buffer)) in all, \
            \(space == nil ? "no colour space" : "colour space there"), \(ProcessState())
            """)
        }
        // Origin at the upper left, in units of the picture.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width), y: -CGFloat(height))

        var (start, index) = (0, 0)
        while index < scenes.count - 1, number - start >= scenes[index].length {
            start += scenes[index].length
            index += 1
        }
        paint(scenes[index], number - start, seed: number, context)
        for case let .dissolve(over) in scenes[index].disturbances where index > 0 && number - start < over {
            context.setAlpha(1 - Double(number - start + 1) / Double(over + 1))
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            paint(scenes[index - 1], scenes[index - 1].length + number - start, seed: number, context)
            context.endTransparencyLayer()
            context.setAlpha(1)
        }
        if isNumbered { NumberStrip.draw(number, context) }
    }

    private func paint(_ still: Scene.Still, _ context: CGContext) {
        guard let source = CGImageSourceCreateWithURL(Scene.Still.file(still.name) as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
        context.saveGState()
        switch rotation {
        case 90: context.concatenate(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1))
        case 180: context.concatenate(CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1, ty: 1))
        case 270: context.concatenate(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1, ty: 0))
        default: break
        }
        // Images are drawn from the lower left.
        context.translateBy(x: 0, y: 1)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        context.restoreGState()
    }

    /// A pan needs more picture than is seen at once.
    private func pan(_ scene: Scene, _ k: Int, _ context: CGContext, _ draw: () -> Void) {
        context.saveGState()
        if scene.pan != 0 {
            context.translateBy(x: -min(scene.pan * Double(k), 0.5), y: -0.25)
            context.scaleBy(x: 1.5, y: 1.5)
        }
        draw()
        context.restoreGState()
    }

    private func paintHands(_ k: Int, _ context: CGContext) {
        context.setFillColor(CGColor(gray: 0.9, alpha: 1))
        for (x, phase) in [(0.13, 0.0), (0.3, 2.0)] {
            let t = 1.7 * Double(k) + phase, height = 0.07 * Double(width) / Double(self.height)
            context.fillEllipse(in: CGRect(x: x - 0.035 + 0.015 * sin(t), y: 0.55 + 0.05 * cos(1.3 * t), width: 0.07, height: height))
        }
    }

    private func paint(_ scene: Scene, _ k: Int, seed: Int, _ context: CGContext) {
        if let still = scene.still {
            pan(scene, k, context) { paint(still, context) }
            if case .hands = scene.objects { paintHands(k, context) }
            return
        }
        let fill = { (color: CGColor, rect: CGRect) in
            context.setFillColor(color)
            context.fill(rect)
        }
        let background = { (look: Int) in
            var random = Dice(seed: UInt64(look) + 1)
            fill(random.color(0.25 ... 0.6), CGRect(x: 0, y: 0, width: 1, height: 1))
            for _ in 0 ..< 14 {
                let rect = CGRect(x: random.next(-0.1 ... 0.9), y: random.next(-0.1 ... 0.9), width: random.next(0.05 ... 0.4), height: random.next(0.05 ... 0.4))
                fill(random.color(0.1 ... 0.9), rect)
            }
            return random.color(0.5 ... 1)
        }
        var shape = CGColor(gray: 1, alpha: 1)
        pan(scene, k, context) { shape = background(scene.look) }
        for case let .pan(at, lasting) in scene.disturbances where k >= at {
            let way = 0.75 * Double(min(k - at + 1, lasting))
            for part in Int(way) ... Int(way) + 1 {
                context.saveGState()
                context.translateBy(x: Double(part) - way, y: 0)
                context.clip(to: CGRect(x: 0, y: 0, width: 1, height: 1))
                _ = background(scene.look + 1000 * part)
                context.restoreGState()
            }
        }
        context.setFillColor(shape)
        switch scene.objects {
        case .none: break
        case .hands: paintHands(k, context)
        case .slow:
            for (phase, size) in [(0.0, 0.2), (2.0, 0.12)] {
                let t = Double(k) / 90 + phase
                context.fillEllipse(in: CGRect(x: 0.4 + 0.3 * sin(t), y: 0.35 + 0.2 * cos(1.3 * t), width: size, height: size * Double(width) / Double(height)))
            }
        case .left:
            let t = Double(k) / 8
            context.fillEllipse(in: CGRect(x: 0.15 + 0.04 * sin(t), y: 0.5 + 0.08 * cos(t), width: 0.09, height: 0.09 * Double(width) / Double(height)))
        case .across:
            let height = 0.12 * Double(width) / Double(self.height)
            context.fillEllipse(in: CGRect(x: Scene.Objects.across(k, of: scene.length) - 0.06, y: 0.45 - height / 2, width: 0.12, height: height))
        case .fast:
            for phase in [0.0, 1.7] {
                let t = Double(k) / 2.5 + phase
                context.fillEllipse(in: CGRect(x: 0.3 + 0.4 * sin(t), y: 0.1 + 0.2 * cos(1.7 * t), width: 0.3, height: 0.6))
            }
        }
        for disturbance in scene.disturbances {
            switch disturbance {
            case .flicker:
                fill(CGColor(gray: 0, alpha: k.isMultiple(of: 2) ? 0 : 0.18), CGRect(x: 0, y: 0, width: 1, height: 1))
            case .noise:
                var grain = Dice(seed: UInt64(seed) &* 7919 &+ 3)
                for _ in 0 ..< 1500 {
                    let spot = CGRect(x: grain.next(0 ... 1), y: grain.next(0 ... 1), width: 0.008, height: 0.012)
                    fill(CGColor(gray: grain.next(0 ... 1), alpha: 0.35), spot)
                }
            case let .fadeOut(over, black):
                let position = Double(k - (scene.length - black - over) + 1) / Double(over)
                fill(CGColor(gray: 0, alpha: min(max(position, 0), 1)), CGRect(x: 0, y: 0, width: 1, height: 1))
            case let .flash(at, lasting) where (at ..< at + lasting).contains(k):
                fill(CGColor(gray: 1, alpha: 0.98), CGRect(x: 0, y: 0, width: 1, height: 1))
            case let .blackout(at, lasting) where (at ..< at + lasting).contains(k):
                fill(CGColor(gray: 0, alpha: 1), CGRect(x: 0, y: 0, width: 1, height: 1))
            case .flash, .blackout, .dissolve, .pan: break
            }
        }
    }
}

/// Small repeatable random numbers (SplitMix64).
private struct Dice {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next(_ range: ClosedRange<Double>) -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return range.lowerBound + Double((z ^ (z >> 31)) >> 11) / Double(1 << 53) * (range.upperBound - range.lowerBound)
    }

    mutating func color(_ range: ClosedRange<Double>) -> CGColor {
        CGColor(red: next(range), green: next(range), blue: next(range), alpha: 1)
    }
}

/// The number of a picture as 18 columns at the lower edge. Each bit stands twice, below as its opposite, so every strip
/// is equally bright and a strip that is blurred or blended cannot be read as another number.
enum NumberStrip {
    static let bits = 18
    static let height = 1.0 / 6

    static func draw(_ number: Int, _ context: CGContext) {
        for bit in 0 ..< bits {
            for row in 0 ..< 2 {
                let isLit = (number >> bit & 1 == 1) == (row == 0)
                context.setFillColor(CGColor(gray: isLit ? 1 : 0, alpha: 1))
                context.fill(CGRect(
                    x: Double(bit) / Double(bits), y: 1 - height + Double(row) * height / 2,
                    width: 1 / Double(bits), height: height / 2
                ))
            }
        }
    }

    /// Reads the brightness plane of a buffer, 8 bits or more. Nil if a block is neither clearly light nor dark.
    static func read(_ buffer: CVPixelBuffer) -> Int? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPlaneCount(buffer) == 2, let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        let (width, height) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer))
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let isWide = ![
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        ].contains(CVPixelBufferGetPixelFormatType(buffer))

        func brightness(_ bit: Int, _ row: Int) -> Int {
            let x = (2 * bit + 1) * width / (2 * bits)
            let y = Int((1 - Self.height + (Double(row) + 0.5) * Self.height / 2) * Double(height))
            // The upper byte of the 16 bits in which deeper formats store a value.
            return Int(base.load(fromByteOffset: y * stride + (isWide ? 2 * x + 1 : x), as: UInt8.self))
        }
        var number = 0
        for bit in 0 ..< bits {
            let difference = brightness(bit, 0) - brightness(bit, 1)
            guard abs(difference) > 100 else { return nil }
            if difference > 0 { number |= 1 << bit }
        }
        return number
    }
}
