// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreVideo
import Testing
@testable import ReframeCore

/// The later tests are only as good as the videos they read.
struct TestVideoTests {
    /// Mean difference in brightness between two drawn pictures, 0 to 255.
    func difference(_ a: Int, _ b: Int, _ scenes: [Scene]) throws -> Double {
        let pictures = try [a, b].map { number -> [UInt8] in
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 160, 90, kCVPixelFormatType_32BGRA, nil, &buffer)
            let canvas = try #require(buffer)
            try Painter(width: 160, height: 90, scenes: scenes, isNumbered: false).draw(number, into: canvas)
            CVPixelBufferLockBaseAddress(canvas, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(canvas, .readOnly) }
            let base = try #require(CVPixelBufferGetBaseAddress(canvas)), stride = CVPixelBufferGetBytesPerRow(canvas)
            return (0 ..< 90).flatMap { y in (0 ..< 160).map { base.load(fromByteOffset: y * stride + 4 * $0 + 1, as: UInt8.self) } }
        }
        return zip(pictures[0], pictures[1]).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(160 * 90)
    }

    /// A picture that cannot be drawn is an error of one test and says why. It must not end all the others.
    @Test func whatCannotBeDrawnSaysWhy() throws {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 160, 90, kCVPixelFormatType_32BGRA, nil, &buffer)
        let small = try #require(buffer), painter = Painter(width: 320, height: 180, scenes: [Scene(length: 1)], isNumbered: false)
        let error = #expect(throws: TestVideo.Failure.self) { try painter.draw(0, into: small) }
        let text = try #require(error).description
        #expect(text.contains("320x180: lock 0, address 0x") && text.contains("buffer 160x90") && text.contains(" MB, "), "\(text)")
    }

    @Test func scenesChangeOnTheirFrame() throws {
        let scenes = [Scene(length: 10, look: 1), Scene(length: 10, look: 2)]
        #expect(try difference(8, 9, scenes) < 5)
        #expect(try difference(9, 10, scenes) > 20)
        #expect(try difference(10, 11, scenes) < 5)
    }

    @Test func disturbancesAreVisible() throws {
        let still = Scene(length: 50, look: 3, objects: .none)
        #expect(try difference(4, 5, [still]) == 0)
        var scene = still
        scene.objects = .fast
        #expect(try difference(4, 5, [scene]) > 5)
        for disturbance in [Scene.Disturbance.flicker, .noise] {
            scene = still
            scene.disturbances = [disturbance]
            #expect(try difference(4, 5, [scene]) > 5)
        }
        scene = still
        scene.disturbances = [.fadeOut(over: 10, black: 5)]
        #expect(try difference(20, 34, [scene]) == 0)
        #expect(try difference(39, 40, [scene]) > 0)
        #expect(try difference(45, 49, [scene]) == 0)
        #expect(try difference(0, 45, [scene]) > 50)
    }
}
