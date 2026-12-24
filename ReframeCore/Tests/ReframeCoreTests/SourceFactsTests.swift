// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Testing
import VideoToolbox
@testable import ReframeCore

extension FrameSourceTests {
    @Suite(.serialized) struct Facts {
        /// Opens a video of 30 pictures, checks that every one of them can be read, and returns the facts.
        func facts(_ change: (inout TestVideo) -> Void) async throws -> SourceFacts {
            var video = TestVideo.constant((25, 1), timescale: 600, count: 30)
            change(&video)
            return try await video.use { url in
                let source = try await Source(url: url)
                #expect(try await source.frames().numbers() == Array(0 ..< 30))
                for try await frame in source.frames(0 ..< 1) {
                    #expect(CVPixelBufferGetPixelFormatType(frame.pixelBuffer) == source.facts.pixelFormat)
                    #expect(CVPixelBufferGetWidth(frame.pixelBuffer) == video.width)
                }
                return source.facts
            }
        }

        @Test func h264() async throws {
            let facts = try await facts { _ in }
            #expect(facts.codec == "avc1")
            #expect((facts.width, facts.height) == (320, 180))
            #expect((facts.bitDepth, facts.chroma, facts.isFullRange) == (8, .half, false))
            #expect(facts.colorPrimaries == AVVideoColorPrimaries_ITU_R_709_2)
            #expect(facts.transferFunction == AVVideoTransferFunction_ITU_R_709_2)
            #expect(facts.yCbCrMatrix == AVVideoYCbCrMatrix_ITU_R_709_2)
            #expect(facts.duration.cmTime == CMTime(value: 720, timescale: 600))
            #expect(facts.nominalRate == 25)
            #expect(facts.edits == [.init(start: MediaTime(value: 0, timescale: 600), duration: MediaTime(value: 720, timescale: 600), mediaStart: MediaTime(value: 0, timescale: 600))])
            #expect(facts.sound == nil)
            #expect(facts.isDecodable)
            let ratio: Double = 16.0 / 9.0
            #expect(facts.aspectRatio == ratio)
        }

        @Test(arguments: [(320, 180), (360, 240), (320, 240), (180, 320)]) func ratios(_ width: Int, _ height: Int) async throws {
            let facts = try await facts { ($0.width, $0.height) = (width, height) }
            #expect(facts.aspectRatio == Double(width) / Double(height))
        }

        @Test(arguments: [0, 90, 180, 270]) func rotation(_ degrees: Int) async throws {
            let ratio: Double = degrees % 180 == 0 ? 16.0 / 9.0 : 9.0 / 16.0
            let facts = try await facts { $0.rotation = degrees }
            #expect(facts.rotation == degrees)
            #expect(!facts.isMirrored)
            #expect(facts.aspectRatio == ratio)
        }

        @Test func pixelsThatAreNotSquare() async throws {
            let facts = try await facts { ($0.width, $0.height, $0.pixelAspect) = (360, 288, (16, 11)) }
            #expect((facts.pixelWidth, facts.pixelHeight) == (16, 11))
            let ratio: Double = 5760.0 / 3168.0
            #expect(facts.aspectRatio == ratio)
        }

        @Test(.needs(.hevc8)) func hevc() async throws {
            let facts = try await facts { $0.codec = .hevc }
            #expect(facts.codec == "hvc1")
            #expect((facts.bitDepth, facts.chroma) == (8, .half))
        }

        @Test(.needs(.hevc10)) func hevcWith10Bits() async throws {
            let facts = try await facts { ($0.codec, $0.profile) = (.hevc, kVTProfileLevel_HEVC_Main10_AutoLevel as String) }
            #expect((facts.bitDepth, facts.chroma) == (10, .half))
            #expect(facts.pixelFormat == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        }

        @Test(.needs(.prores422)) func proRes() async throws {
            let facts = try await facts { $0.codec = .proRes422 }
            #expect(facts.codec == "apcn")
            #expect((facts.bitDepth, facts.chroma) == (10, .wide))
        }

        @Test(.needs(.hevc10)) func openGate() async throws {
            var video = TestVideo.constant((24000, 1001), timescale: 24000, count: 8)
            (video.width, video.height, video.codec, video.profile) = (5952, 3968, .hevc, kVTProfileLevel_HEVC_Main10_AutoLevel as String)
            try await video.use { url in
                let source = try await Source(url: url)
                #expect(source.facts.aspectRatio == 1.5)
                #expect(source.facts.bitDepth == 10)
                #expect(try await source.frames().numbers() == Array(0 ..< 8))
            }
        }
    }
}
