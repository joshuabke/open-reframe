// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Foundation
import Testing
@testable import ReframeCore

let everything = Crop(cx: 0.5, cy: 0.5, w: 1, h: 1)

/// Facts of a picture nobody filmed.
func facts(
    _ width: Int, _ height: Int, tags: ColorTags = .rec709, rotation: Int = 0, isMirrored: Bool = false, chromaLocation: String? = nil
) throws -> SourceFacts {
    var facts = try JSONDecoder().decode(SourceFacts.self, from: Data("""
    {"width": \(width), "height": \(height), "pixelWidth": 1, "pixelHeight": 1, "rotation": \(rotation), "isMirrored": \(isMirrored),
     "codec": "hvc1", "bitDepth": 10, "chroma": "4:2:0", "isFullRange": false, "isDecodable": true,
     "duration": {"value": 1, "timescale": 1}, "nominalRate": 25, "edits": []}
    """.utf8))
    (facts.colorPrimaries, facts.transferFunction, facts.yCbCrMatrix, facts.chromaLocation) = (tags.primaries, tags.transfer, tags.matrix, chromaLocation)
    return facts
}

@Suite(.needs(.metal)) struct PictureDrawingTests {
    static let hlg = ColorTags(primaries: AVVideoColorPrimaries_ITU_R_2020, transfer: AVVideoTransferFunction_ITU_R_2100_HLG, matrix: AVVideoYCbCrMatrix_ITU_R_2020)
    static let pq = ColorTags(primaries: AVVideoColorPrimaries_ITU_R_2020, transfer: AVVideoTransferFunction_SMPTE_ST_2084_PQ, matrix: AVVideoYCbCrMatrix_ITU_R_2020)

    /// The GPU of this machine reads and writes planes of 8 and 16 bit without losing a value.
    @Test(arguments: [
        kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr10BiPlanarFullRange,
    ]) func everyValueSurvives(_ format: OSType) throws {
        let highest = PlaneFormat(format)!.highestCode + 1
        let picture = makePicture(128, 64, format), result = makePicture(128, 64, format)
        picture.paint(0) { x, y in (Double(y * 128 + x).truncatingRemainder(dividingBy: highest), 0) }
        picture.paint(1) { x, y in (Double(y * 64 + x).truncatingRemainder(dividingBy: highest), highest - 1 - Double(y * 64 + x).truncatingRemainder(dividingBy: highest)) }
        try PictureDrawing(facts(128, 64), to: format).draw(picture, everything, into: result)
        for channel in 0 ..< 3 { #expect(result.values(channel).codes == picture.values(channel).codes) }
    }

    /// All that `SourceFacts.pixelFormat` may ask the decoder for, into both depths of an export.
    @Test func everyFormat() throws {
        var facts = try facts(64, 32)
        for chroma in [SourceFacts.Chroma.half, .wide, .full] {
            for depth in [8, 10, 12] {
                for isFullRange in [false, true] {
                    (facts.chroma, facts.bitDepth, facts.isFullRange) = (chroma, depth, isFullRange)
                    let format = try #require(PlaneFormat(facts.pixelFormat), "\(chroma) \(depth) \(isFullRange)")
                    let picture = makePicture(64, 32, facts.pixelFormat)
                    // 60 % grey with a little colour.
                    let y = format.levels(of: 0), c = format.levels(of: 1)
                    picture.fill(y.zero + 0.6 * y.span, c.zero + 0.1 * c.span, c.zero - 0.2 * c.span)
                    for target in [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange] {
                        let result = makePicture(48, 48, target), step = target == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ? 1.0 : 4
                        try PictureDrawing(facts, to: target).draw(picture, Crop(cx: 0.4, cy: 0.5, w: 0.5, h: 0.9), into: result)
                        for (channel, expected) in [16 + 0.6 * 219, 128 + 0.1 * 224, 128 - 0.2 * 224].enumerated() {
                            let values = result.values(channel).codes
                            #expect(values.allSatisfy { abs($0 - expected * step) <= 0.5 * step + 0.51 }, "\(chroma) \(depth) \(isFullRange): \(values[0]), not \(expected * step)")
                        }
                    }
                }
            }
        }
    }

    /// A spot in brightness and in both colours at the same place of the scene, sampled the way each format does it.
    /// It has to come out at one place, for every turn, mirrored or not.
    @Test func colourSitsOnBrightness() throws {
        let layouts: [(OSType, String?, across: (first: Double, spacing: Double), down: (first: Double, spacing: Double))] = [
            (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, nil, (0.5, 2), (1, 2)),
            (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, "Left", (0.5, 2), (1, 2)),
            (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, "TopLeft", (0.5, 2), (0.5, 2)),
            (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, "Center", (1, 2), (1, 2)),
            (kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange, nil, (0.5, 2), (0.5, 1)),
            (kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange, nil, (0.5, 1), (0.5, 1)),
        ]
        let (width, height) = (200, 120)
        let place = (x: 90.3, y: 52.8)
        let spot = { (x: Double, y: Double) in exp(-((x - place.x) * (x - place.x) + (y - place.y) * (y - place.y)) / (2 * 36)) }
        var worst = 0.0
        for (format, location, across, down) in layouts {
            let picture = makePicture(width, height, format)
            picture.paint(0) { x, y in (200 + 600 * spot(Double(x) + 0.5, Double(y) + 0.5), 0) }
            picture.paint(1) { x, y in
                let value = spot(across.first + Double(x) * across.spacing, down.first + Double(y) * down.spacing)
                return (512 + 300 * value, 512 - 300 * value)
            }
            for rotation in [0, 90, 180, 270] {
                for isMirrored in [false, true] {
                    // The way a player turns it: flip and turn around the origin, then move it back into view.
                    let turn = CGAffineTransform(scaleX: isMirrored ? -1 : 1, y: 1)
                        .concatenating(CGAffineTransform(rotationAngle: CGFloat(rotation) * .pi / 180))
                    let whole = CGRect(x: 0, y: 0, width: width, height: height).applying(turn)
                    let shown = CGPoint(x: place.x, y: place.y).applying(turn)
                    let seen = (x: (shown.x - whole.minX) / whole.width, y: (shown.y - whole.minY) / whole.height)
                    let crop = Crop(cx: 0.48, cy: 0.52, w: 0.71, h: 0.83)
                    // A little larger and narrower than the Crop.
                    let result = makePicture(160, 240, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
                    try PictureDrawing(facts(width, height, rotation: rotation, isMirrored: isMirrored, chromaLocation: location), to: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
                        .draw(picture, crop, into: result)
                    let expected = (x: (seen.x - crop.cx + crop.w / 2) / crop.w * 160, y: (seen.y - crop.cy + crop.h / 2) / crop.h * 240)
                    let brightness = result.values(0).spot(on: 200), blue = result.values(1).spot(on: 512), red = result.values(2).spot(on: 512)
                    let found = [
                        (brightness.x + 0.5, brightness.y + 0.5), (2 * blue.x + 0.5, 2 * blue.y + 1), (2 * red.x + 0.5, 2 * red.y + 1),
                    ]
                    for (x, y) in found { worst = max(worst, abs(x - expected.x), abs(y - expected.y)) }
                    #expect(found.allSatisfy { abs($0.0 - expected.x) < 0.03 && abs($0.1 - expected.y) < 0.03 }, "\(location ?? "none") \(rotation) \(isMirrored): \(found), not \(expected)")
                    #expect(CVBufferCopyAttachment(result, kCVImageBufferChromaLocationTopFieldKey, nil) as? String == "Left")
                }
            }
        }
        print("colour and brightness off by \(worst) px at most")
    }

    /// The object of the prototype: a soft spot under a slow pan, 40 pixels of the Source in 120 frames.
    @Test(arguments: [(360, 640), (202, 360), (90, 160)]) func aSlowPanDoesNotJitter(_ width: Int, _ height: Int) throws {
        let picture = makePicture(640, 360, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        picture.paint(0) { x, y in (64 + 800 * exp(-(pow(Double(x) - 320, 2) + pow(Double(y) - 180, 2)) / (2 * 14 * 14)), 0) }
        picture.paint(1) { _, _ in (512, 512) }
        let drawing = try PictureDrawing(facts(640, 360), to: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: Double(width) / Double(height), rate: FrameRate(30))
        let path = CropPath(start: KeyCrop(cx: 0.47, cy: 0.5, s: 0.9), end: KeyCrop(cx: 0.53, cy: 0.5, s: 0.9))
        let result = makePicture(width, height, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        var errors: [Double] = []
        for frame in 0 ..< 120 {
            let crop = formula.crop(path, zoom: 1, at: frame, of: 120)
            try drawing.draw(picture, crop, into: result)
            errors.append(result.values(0).spot(on: 64).x + 0.5 - (320.5 / 640 - crop.cx + crop.w / 2) / crop.w * Double(width))
        }
        let off = errors.map(abs).max()!, jump = zip(errors, errors.dropFirst()).map { abs($1 - $0) }.max()!
        print("pan at \(width)x\(height): off by \(off) px at most, \(jump) px from frame to frame")
        // Rounding to 10 bit alone moves the measured centre by as much. The same sum without it stays below 0.0002.
        #expect(off < 0.006 && jump < 0.01)

        // A still Crop gives the same picture, whatever was drawn before.
        let still = formula.crop(path, zoom: 1, at: 33, of: 120)
        try drawing.draw(picture, still, into: result)
        let first = result.values(0).codes
        try drawing.draw(picture, everything, into: result)
        try drawing.draw(picture, still, into: result)
        #expect(result.values(0).codes == first)
    }

    /// They share the room for the first step, and none may get the rows of another.
    @Test func picturesStartedTogetherStayApart() throws {
        let format = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let pictures = (0 ..< 6).map { number in
            let picture = makePicture(1920, 1080, format)
            picture.paint(0) { x, y in (Double(20 + (x * (number + 1) + y * 3) / 7 % 200), 0) }
            picture.paint(1) { x, y in (Double(60 + (x + y * number) % 130), Double(40 + 30 * number)) }
            return picture
        }
        let drawing = try PictureDrawing(facts(1920, 1080), to: format)
        let alone = pictures.map { _ in makePicture(640, 360, format) }, together = pictures.map { _ in makePicture(640, 360, format) }
        for (picture, result) in zip(pictures, alone) { try drawing.draw(picture, everything, into: result) }
        let pending = try zip(pictures, together).map { try drawing.start($0, everything, into: $1) }
        for each in pending.reversed() { try each.wait() }
        for (one, other) in zip(alone, together) {
            for channel in 0 ..< 3 { #expect(one.values(channel).codes == other.values(channel).codes) }
        }
    }

    /// Halving on the way in moves nothing, for every kind of planes, also where a side has an odd number of samples.
    @Test func theQuickWayLooksTheSame() throws {
        let (width, height) = (1202, 902)
        for (format, across, down) in [
            (kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, 2.0, 2.0), (kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, 2, 2),
            (kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange, 2, 1), (kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange, 1, 1),
        ] {
            let step = PlaneFormat(format)!.depth == 8 ? 1.0 : 4
            // Soft shapes, a hard edge and a bright rim.
            let scene = { (x: Double, y: Double) in
                x > 1150 || y < 40 ? 0.9 : 0.4 + 0.3 * sin(x / 23) * cos(y / 17) + (x + 0.4 * y > 700 ? 0.2 : 0)
            }
            let picture = makePicture(width, height, format)
            picture.paint(0) { x, y in (step * (16 + 219 * scene(Double(x) + 0.5, Double(y) + 0.5)), 0) }
            picture.paint(1) { x, y in
                let value = scene(0.5 + across * Double(x), down * (Double(y) + 0.5))
                return (step * (30 + 190 * value), step * (225 - 190 * value))
            }
            let results = try [false, true].map { isQuick in
                let result = makePicture(400, 300, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                try PictureDrawing(facts(width, height), to: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, isQuick: isQuick).draw(picture, everything, into: result)
                return (0 ..< 3).map { result.values($0).codes }
            }
            for channel in 0 ..< 3 {
                let off = zip(results[0][channel], results[1][channel]).map { $0 - $1 }
                let mean = off.reduce(0, +) / Double(off.count), typical = (off.reduce(0) { $0 + $1 * $1 } / Double(off.count)).squareRoot()
                print("quick, \(format.fourCharacters) channel \(channel): off by \(typical) of 255, \(off.map(abs).max()!) at most")
                #expect(abs(mean) < 0.1 && typical < 1.5, "\(format.fourCharacters) \(channel): \(mean) \(typical)")
            }
        }
    }

    /// Stripes finer than the result can show become grey. Without the wider filter they come back as coarse ones.
    @Test func fineDetailDoesNotFlicker() throws {
        let picture = makePicture(640, 360, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange), result = makePicture(150, 90, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        picture.paint(0) { x, _ in (128 + 100 * sin(Double(x) * 2 * .pi / 3.7), 0) }
        picture.paint(1) { _, _ in (128, 128) }
        try PictureDrawing(facts(640, 360), to: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange).draw(picture, Crop(cx: 0.5, cy: 0.5, w: 0.9, h: 1), into: result)
        let values = result.values(0).codes
        print("fine stripes of 100 leave \(values.map { abs($0 - 128) }.max()!)")
        #expect(values.allSatisfy { abs($0 - 128) <= 3 })
    }

    /// Log is a curve like any other here: the codes stay.
    @Test func aRampKeepsItsValues() throws {
        let log = ColorTags(primaries: AVVideoColorPrimaries_ITU_R_2020, transfer: nil, matrix: AVVideoYCbCrMatrix_ITU_R_2020)
        let picture = makePicture(1024, 32, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange), result = makePicture(512, 32, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        picture.paint(0) { x, _ in (Double(x), 0) }
        picture.paint(1) { _, _ in (512, 512) }
        let drawing = try PictureDrawing(facts(1024, 32, tags: log), to: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        #expect(drawing.tags == log)
        try drawing.draw(picture, everything, into: result)
        let values = result.values(0)
        // Two pixels become one, with a value between theirs.
        #expect((4 ..< 508).allSatisfy { abs(values[$0, 16] - (2 * Double($0) + 0.5)) <= 0.51 })
    }

    // MARK: HDR

    /// Codes of 10 bit for light of the display in cd/m², red, green and blue of Rec.2020.
    private func codes(_ light: [Double], isPQ: Bool) -> (Double, Double, Double) {
        let brightness = 0.2627 * light[0] + 0.678 * light[1] + 0.0593 * light[2]
        let signal = light.map { light in
            if isPQ {
                let y = pow(light / 10000, 2610.0 / 16384)
                return pow((0.8359375 + 18.8515625 * y) / (1 + 18.6875 * y), 78.84375)
            }
            // Back through the system gamma of a display of 1000 cd/m².
            let scene = brightness == 0 ? 0 : light / 1000 * pow(brightness / 1000, -0.2 / 1.2)
            return scene <= 1.0 / 12 ? (3 * scene).squareRoot() : 0.17883277 * Foundation.log(12 * scene - 0.28466892) + 0.55991073
        }
        let y = 0.2627 * signal[0] + 0.678 * signal[1] + 0.0593 * signal[2]
        return (64 + 876 * y, 512 + 896 * (signal[2] - y) / 1.8814, 512 + 896 * (signal[0] - y) / 1.4746)
    }

    private func drawn(_ light: [Double], isPQ: Bool) throws -> [Double] {
        let picture = makePicture(32, 32, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange), result = makePicture(16, 16, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        let (y, cb, cr) = codes(light, isPQ: isPQ)
        picture.fill(y, cb, cr)
        let drawing = try PictureDrawing(facts(32, 32, tags: isPQ ? Self.pq : Self.hlg), to: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        #expect(drawing.tags == .rec709)
        try drawing.draw(picture, everything, into: result)
        return (0 ..< 3).map { result.values($0)[4, 4] }
    }

    /// The same light looks the same, whether it was stored as HLG or as PQ.
    @Test func bothKindsOfHDRLookTheSame() throws {
        #expect(abs(codes([203, 203, 203], isPQ: false).0 - 721) < 1 && abs(codes([203, 203, 203], isPQ: true).0 - 573) < 2)
        var greys: [Double] = []
        for light in [0.0, 1, 5, 20, 50, 100, 150, 203, 300, 500, 800, 1000] {
            let (hlg, pq) = (try drawn([light, light, light], isPQ: false), try drawn([light, light, light], isPQ: true))
            print("\(light) cd/m²: HLG \(hlg), PQ \(pq)")
            #expect(zip(hlg, pq).allSatisfy { abs($0 - $1) <= 1 })
            #expect(hlg[1 ... 2].allSatisfy { $0 == 128 } && pq[1 ... 2].allSatisfy { $0 == 128 })
            // Up to half of white it is the light itself, shown with a gamma of 2.4.
            if light <= 100 { #expect(abs(hlg[0] - (16 + 219 * pow(light / 203, 1 / 2.4))) <= 1) }
            greys.append(hlg[0])
        }
        // White on paper is nearly as bright as Rec.709 can be, and what is brighter still differs.
        #expect((205 ... 218).contains(greys[7]))
        #expect(zip(greys, greys.dropFirst()).allSatisfy { $1 > $0 } && greys[11] == 235)
        for light in [[200.0, 40, 30], [30, 150, 40], [20, 30, 180], [600, 300, 100], [90, 60, 45]] {
            let (hlg, pq) = (try drawn(light, isPQ: false), try drawn(light, isPQ: true))
            print("\(light): HLG \(hlg), PQ \(pq)")
            #expect(zip(hlg, pq).allSatisfy { abs($0 - $1) <= 2 })
        }
    }

    /// The primaries are converted: a grey of Rec.2020 with a little red has more of it in the smaller Rec.709.
    @Test func coloursOfHDR() throws {
        // Light in Rec.709 and the same in Rec.2020 (BT.2087).
        let light = [80.0, 40, 30]
        let wide = [[0.6274, 0.3293, 0.0433], [0.0691, 0.9195, 0.0114], [0.0164, 0.0880, 0.8956]].map { zip($0, light).reduce(0) { $0 + $1.0 * $1.1 } }
        let signal = light.map { pow($0 / 203, 1 / 2.4) }
        let y = 0.2126 * signal[0] + 0.7152 * signal[1] + 0.0722 * signal[2]
        let expected = [16 + 219 * y, 128 + 224 * (signal[2] - y) / 1.8556, 128 + 224 * (signal[0] - y) / 1.5748]
        for isPQ in [false, true] {
            let found = try drawn(wide, isPQ: isPQ)
            #expect(zip(found, expected).allSatisfy { abs($0 - $1) <= 1.5 }, "\(found), not \(expected)")
        }
    }

    /// In 10 bit HDR stays what it is.
    @Test func hdrIn10BitKeepsItsValues() throws {
        let picture = makePicture(64, 32, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange), result = makePicture(64, 32, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        picture.fill(721, 480, 560)
        // How bright the display was on which the film was made.
        CVBufferSetAttachment(picture, kCVImageBufferContentLightLevelInfoKey, Data([3, 232, 1, 144]) as CFData, .shouldPropagate)
        let drawing = try PictureDrawing(facts(64, 32, tags: Self.hlg), to: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        try drawing.draw(picture, everything, into: result)
        #expect(drawing.tags == Self.hlg)
        #expect(CVBufferCopyAttachment(result, kCVImageBufferTransferFunctionKey, nil) as? String == Self.hlg.transfer)
        #expect(CVBufferCopyAttachment(result, kCVImageBufferContentLightLevelInfoKey, nil) as? Data == Data([3, 232, 1, 144]))
        #expect([0, 1, 2].map { result.values($0)[5, 5] } == [721, 480, 560])
    }
}

@Suite struct ResamplingTests {
    @Test func weights() {
        for step in [0.3, 1, 1.7, 5, -2.2] {
            let count = Int(50 / abs(step))
            let resampling = Resampling(.init(origin: step > 0 ? -0.4 : 50, step: step, count: count), samples: 51)
            #expect(resampling.used.lowerBound >= 0 && resampling.used.upperBound <= 51)
            for index in 0 ..< count {
                let own = resampling.weights[index * resampling.taps ..< (index + 1) * resampling.taps]
                #expect(abs(own.reduce(0, +) - 1) < 1e-5)
                // Nothing is moved: the samples balance around the place they stand for.
                let place = min(max((step > 0 ? -0.4 : 50) + Double(index) * step, 0), 50)
                let centre = own.enumerated().reduce(0) { $0 + Double($1.element) * (Double(resampling.first[index]) + Double($1.offset)) }
                if place > 3 * max(1, abs(step)), place < 50 - 3 * max(1, abs(step)) { #expect(abs(centre - place) < (abs(step) <= 1 ? 1e-5 : 0.03)) }
            }
        }
        // Pixel on pixel nothing is mixed.
        let same = Resampling(.init(origin: 0, step: 1, count: 20), samples: 20)
        for index in 0 ..< 20 {
            for tap in 0 ..< same.taps { #expect(same.weights[index * same.taps + tap] == (Int(same.first[index]) + tap == index ? 1 : 0)) }
        }
        // A picture with fewer samples than the filter wants.
        let small = Resampling(.init(origin: 0, step: 0.5, count: 4), samples: 2)
        #expect(small.taps == 2 && small.first.allSatisfy { $0 == 0 })
    }
}
