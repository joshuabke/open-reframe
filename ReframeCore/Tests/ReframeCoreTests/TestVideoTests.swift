// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreVideo
import Testing
@testable import ReframeCore

/// The later tests are only as good as the videos they read.
struct TestVideoTests {
    /// Mean difference in brightness between two drawn pictures, 0 to 255.
    func difference(_ a: Int, _ b: Int, _ scenes: [Scene]) -> Double {
        let pictures = [a, b].map { number -> [UInt8] in
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 160, 90, kCVPixelFormatType_32BGRA, nil, &buffer)
            Painter(width: 160, height: 90, scenes: scenes, isNumbered: false).draw(number, into: buffer!)
            CVPixelBufferLockBaseAddress(buffer!, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer!, .readOnly) }
            let base = CVPixelBufferGetBaseAddress(buffer!)!, stride = CVPixelBufferGetBytesPerRow(buffer!)
            return (0 ..< 90).flatMap { y in (0 ..< 160).map { base.load(fromByteOffset: y * stride + 4 * $0 + 1, as: UInt8.self) } }
        }
        return zip(pictures[0], pictures[1]).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(160 * 90)
    }

    @Test func scenesChangeOnTheirFrame() {
        let scenes = [Scene(length: 10, look: 1), Scene(length: 10, look: 2)]
        #expect(difference(8, 9, scenes) < 5)
        #expect(difference(9, 10, scenes) > 20)
        #expect(difference(10, 11, scenes) < 5)
    }

    @Test func disturbancesAreVisible() {
        let still = Scene(length: 50, look: 3, objects: .none)
        #expect(difference(4, 5, [still]) == 0)
        var scene = still
        scene.objects = .fast
        #expect(difference(4, 5, [scene]) > 5)
        for disturbance in [Scene.Disturbance.flicker, .noise] {
            scene = still
            scene.disturbances = [disturbance]
            #expect(difference(4, 5, [scene]) > 5)
        }
        scene = still
        scene.disturbances = [.fadeOut(over: 10, black: 5)]
        #expect(difference(20, 34, [scene]) == 0)
        #expect(difference(39, 40, [scene]) > 0)
        #expect(difference(45, 49, [scene]) == 0)
        #expect(difference(0, 45, [scene]) > 50)
    }
}
