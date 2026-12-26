// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import UIKit

/// A small generated video: every scene has colours and shapes of its own, so between two of them is a Cut.
struct TestVideo {
    var rate: Int32 = 25
    /// In frames.
    var scenes: [Int]
    var size = CGSize(width: 640, height: 360)
    /// What is seen in some scenes, by their number. In all others a disc drifts over shapes.
    var pictures: [Int: Picture] = [:]
    /// The file says HLG. The app goes by that.
    var isHDR = false

    enum Picture {
        /// Shapes only: no Subject.
        case shapes
        /// A disc goes through the picture from left to right, once in the length of the scene.
        case across
        /// A picture of the film in the mockups, with people.
        case film(String)
        /// The same, and a disc that goes to and fro quickly at the left edge.
        case filmAndDisc(String)

        fileprivate var image: UIImage? {
            let name: String
            switch self {
            case .film(let film), .filmAndDisc(let film): name = film
            default: return nil
            }
            let file = URL(filePath: #filePath).appending(path: "../../docs/mockups/iphone-app/img/\(name).jpg").standardized
            return UIImage(contentsOfFile: file.path(percentEncoded: false))
        }
    }

    func write(to url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        var settings: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height]
        if isHDR {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        var number: Int64 = 0
        for (index, length) in scenes.enumerated() {
            let background = background(index)
            let disc = { (k: Int) -> Double? in
                switch pictures[index] {
                case nil: 0.4 + 0.3 * sin(Double(k) / 60)
                case .across?: 0.05 + 0.8 * Double(k) / Double(length)
                case .filmAndDisc?: 0.07 + 0.05 * sin(Double(k) / 3)
                default: nil
                }
            }
            for k in 0 ..< length {
                while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
                var buffer: CVPixelBuffer?
                if let pool = adaptor.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) }
                guard let buffer else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
                draw(background, disc(k), into: buffer)
                adaptor.append(buffer, withPresentationTime: CMTime(value: number, timescale: rate))
                number += 1
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    private func background(_ scene: Int) -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            if let film = pictures[scene]?.image { return film.draw(in: CGRect(origin: .zero, size: size)) }
            var random = SystemRandom(state: UInt64(scene + 1) &* 0x9E37_79B9_7F4A_7C15)
            let color = { (random: inout SystemRandom) in
                UIColor(hue: .random(in: 0 ... 1, using: &random), saturation: 0.6, brightness: .random(in: 0.2 ... 0.9, using: &random), alpha: 1)
            }
            color(&random).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for _ in 0 ..< 16 {
                color(&random).setFill()
                context.fill(CGRect(
                    x: size.width * .random(in: -0.1 ... 0.9, using: &random), y: size.height * .random(in: -0.1 ... 0.9, using: &random),
                    width: size.width * .random(in: 0.05 ... 0.35, using: &random), height: size.height * .random(in: 0.05 ... 0.35, using: &random)
                ))
            }
        }.cgImage!
    }

    /// The still background with a disc at this place, from the left.
    private func draw(_ background: CGImage, _ disc: Double?, into buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )!
        context.draw(background, in: CGRect(origin: .zero, size: size))
        guard let disc else { return }
        context.setFillColor(gray: 1, alpha: 1)
        context.fillEllipse(in: CGRect(x: size.width * disc, y: size.height * 0.4, width: 60, height: 60))
    }

    /// The same numbers in every run.
    private struct SystemRandom: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
