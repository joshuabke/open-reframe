// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Metal
import Testing
import Vision
import VideoToolbox
@testable import ReframeCore

/// What this machine can do. The Macs that run the CI are virtual, so tests ask first and are skipped by name.
enum Capability: String, CaseIterable, Sendable {
    case h264, hevc8, hevc10, prores422, metal, vision

    var isThere: Bool {
        get async { await Self.found[self]!.value }
    }

    private static let found: [Capability: Task<Bool, Never>] = Dictionary(uniqueKeysWithValues: allCases.map { capability in
        (capability, Task { await capability.probe() })
    })

    private func probe() async -> Bool {
        switch self {
        case .h264: await canCode(.h264)
        case .hevc8: await canCode(.hevc)
        case .hevc10: await canCode(.hevc, profile: kVTProfileLevel_HEVC_Main10_AutoLevel as String)
        case .prores422: await canCode(.proRes422)
        case .metal: MTLCreateSystemDefaultDevice()?.makeCommandQueue() != nil
        case .vision: canFindFaces()
        }
    }

    private func canCode(_ codec: AVVideoCodecType, profile: String? = nil) async -> Bool {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 5)
        (video.codec, video.profile) = (codec, profile)
        do {
            return try await video.use { url in
                var numbers: [Int?] = []
                for try await frame in try await Source(url: url).frames() { numbers.append(NumberStrip.read(frame.pixelBuffer)) }
                return numbers == [0, 1, 2, 3, 4]
            }
        } catch {
            print("\(rawValue): \(error)")
            return false
        }
    }

    private func canFindFaces() -> Bool {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &buffer)
        guard let buffer else { return false }
        do {
            try Painter(width: 320, height: 180, scenes: [Scene(length: 1)], isNumbered: false).draw(0, into: buffer)
            try VNImageRequestHandler(cvPixelBuffer: buffer).perform([VNDetectFaceRectanglesRequest(), VNDetectHumanRectanglesRequest(), VNGenerateImageFeaturePrintRequest()])
            return true
        } catch {
            print("vision: \(error)")
            return false
        }
    }
}

extension Trait where Self == ConditionTrait {
    static func needs(_ capability: Capability) -> Self {
        .enabled("\(capability.rawValue) does not work on this machine") { await capability.isThere }
    }
}

/// REFRAME_NEEDS names what has to work here, so that a broken build cannot hide behind skipped tests.
@Test func machineCanDoWhatIsExpected() async {
    var there: Set<String> = []
    for capability in Capability.allCases where await capability.isThere { there.insert(capability.rawValue) }
    print("works here: \(there.sorted()), does not: \(Capability.allCases.map(\.rawValue).filter { !there.contains($0) })")
    let needed = (ProcessInfo.processInfo.environment["REFRAME_NEEDS"] ?? "h264").split(separator: ",").map(String.init)
    #expect(there.isSuperset(of: needed))
}
