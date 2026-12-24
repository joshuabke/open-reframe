// Shotwise. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Testing
import VideoToolbox
@testable import ShotwiseCore

/// Where the bytes of the pictures are, in the order they are shown: (start, isKey, offset, length).
func storage(_ url: URL) async throws -> [(CMTime, Bool, Int64, Int64)] {
    let asset = AVURLAsset(url: url)
    let track = try await asset.loadTracks(withMediaType: .video)[0]
    let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder()!
    var all: [(CMTime, Bool, Int64, Int64)] = []
    repeat {
        let (chunk, sample) = (cursor.currentChunkStorageRange, cursor.currentSampleStorageRange)
        all.append((cursor.presentationTimeStamp, cursor.currentSampleSyncInfo.sampleIsFullSync.boolValue, sample.offset, sample.length))
        _ = chunk
    } while cursor.stepInDecodeOrder(byCount: 1) == 1
    return all.sorted { $0.0 < $1.0 }
}

@Suite(.serialized) struct ProbeTests {
    @Test(arguments: [AVVideoCodecType.h264, .hevc, .proRes422]) func damage(_ codec: AVVideoCodecType) async throws {
        var video = TestVideo.constant((25, 1), timescale: 600, count: 150)
        video.codec = codec
        try await video.use { url in
            let map = try await storage(url)
            print("PROBE", codec.rawValue, "keys", map.indices.filter { map[$0].1 })
            print("PROBE sizes", map.prefix(12).map(\.3))
            let key = map.indices.first { $0 > 40 && map[$0].1 } ?? 48
            for mode in ["zero", "random", "payload"] {
                for picture in [0, 20, 21, 22, key, 149] {
                    let target = url.deletingLastPathComponent().appendingPathComponent("damaged.mov")
                    try? FileManager.default.removeItem(at: target)
                    var data = try Data(contentsOf: url)
                    let (offset, length) = (Int(map[picture].2), Int(map[picture].3))
                    switch mode {
                    case "zero": data.replaceSubrange(offset ..< offset + length, with: Data(count: length))
                    case "random": for i in 0 ..< length { data[offset + i] = UInt8(truncatingIfNeeded: i &* 197 &+ (i >> 3) &* 31 &+ 7) }
                    default: for i in 12 ..< length { data[offset + i] = UInt8(truncatingIfNeeded: i &* 197 &+ (i >> 3) &* 31 &+ 7) }
                    }
                    try data.write(to: target)
                    let asset = AVURLAsset(url: target, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
                    let track = try await asset.loadTracks(withMediaType: .video)[0]
                    for start in [0, picture - 1, picture, picture + 1, picture + 2, picture + 5, key - 1, key, key + 1] where start >= 0 && start < 150 {
                        let reader = PictureReader(asset: asset, track: track.trackID, start: CMTime(value: Int64(start) * 24 + (start > 0 ? 12 : 0), timescale: 600), pixelFormat: codec == .proRes422 ? kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                        var got: [String] = []
                        var end = "end"
                        do {
                            while let decoded = try await reader.next() {
                                let at = Int((decoded.time.seconds * 25 + 0.01).rounded(.down))
                                let number = NumberStrip.read(decoded.pixelBuffer)
                                if number != at { got.append("\(at)=\(number.map(String.init) ?? "?")") } else { got.append("\(at)") }
                            }
                        } catch {
                            let e = error as NSError
                            let u = e.userInfo[NSUnderlyingErrorKey] as? NSError
                            end = "\(e.domain) \(e.code) / \(u?.domain ?? "-") \(u?.code ?? 0)"
                        }
                        // Short form: runs of numbers.
                        var runs: [String] = []
                        var from: Int?, last = -9
                        for item in got {
                            if let n = Int(item) {
                                if n != last + 1 { if let from { runs.append("\(from)-\(last)") }; from = n }
                                last = n
                            } else { if let from { runs.append("\(from)-\(last)") }; from = nil; last = -9; runs.append(item) }
                        }
                        if let from { runs.append("\(from)-\(last)") }
                        print("PROBE", codec.rawValue, mode, "pic", picture, "key", key, "start", start, runs.prefix(14).joined(separator: " "), end)
                    }
                }
            }
        }
    }

    @Test func colours() throws {
        for (name, primaries, transfer, matrix) in [
            ("709", kCVImageBufferColorPrimaries_ITU_R_709_2, kCVImageBufferTransferFunction_ITU_R_709_2, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
            ("601", kCVImageBufferColorPrimaries_SMPTE_C, kCVImageBufferTransferFunction_ITU_R_709_2, kCVImageBufferYCbCrMatrix_ITU_R_601_4),
            ("P3", kCVImageBufferColorPrimaries_P3_D65, kCVImageBufferTransferFunction_ITU_R_709_2, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
            ("HLG", kCVImageBufferColorPrimaries_ITU_R_2020, kCVImageBufferTransferFunction_ITU_R_2100_HLG, kCVImageBufferYCbCrMatrix_ITU_R_2020),
            ("PQ", kCVImageBufferColorPrimaries_ITU_R_2020, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ, kCVImageBufferYCbCrMatrix_ITU_R_2020),
            ("untagged", nil, nil, nil),
        ] as [(String, CFString?, CFString?, CFString?)] {
            for format in [kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] {
                var source: CVPixelBuffer?, target: CVPixelBuffer?
                let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary
                CVPixelBufferCreate(nil, 640, 360, format, attributes, &source)
                CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &target)
                guard let source, let target else { continue }
                if let primaries, let transfer, let matrix {
                    CVBufferSetAttachment(source, kCVImageBufferColorPrimariesKey, primaries, .shouldPropagate)
                    CVBufferSetAttachment(source, kCVImageBufferTransferFunctionKey, transfer, .shouldPropagate)
                    CVBufferSetAttachment(source, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate)
                }
                var session: VTPixelTransferSession?
                VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
                VTSessionSetProperty(session!, key: kVTPixelTransferPropertyKey_DestinationColorPrimaries, value: kCVImageBufferColorPrimaries_ITU_R_709_2)
                VTSessionSetProperty(session!, key: kVTPixelTransferPropertyKey_DestinationTransferFunction, value: kCVImageBufferTransferFunction_ITU_R_709_2)
                VTSessionSetProperty(session!, key: kVTPixelTransferPropertyKey_DestinationYCbCrMatrix, value: kCVImageBufferYCbCrMatrix_ITU_R_709_2)
                var line: [String] = []
                for (y, cb, cr) in [(64, 512, 512), (200, 512, 512), (400, 512, 512), (502, 512, 512), (572, 512, 512), (721, 512, 512), (940, 512, 512), (400, 400, 700), (400, 700, 400)] {
                    let shift = format == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange ? 0 : 2
                    CVPixelBufferLockBaseAddress(source, [])
                    for plane in 0 ..< 2 {
                        let base = CVPixelBufferGetBaseAddressOfPlane(source, plane)!, stride = CVPixelBufferGetBytesPerRowOfPlane(source, plane)
                        for row in 0 ..< CVPixelBufferGetHeightOfPlane(source, plane) {
                            for x in 0 ..< 640 {
                                let v = plane == 0 ? y : x % 2 == 0 ? cb : cr
                                if shift == 0 { base.storeBytes(of: UInt16(v << 6), toByteOffset: row * stride + 2 * x, as: UInt16.self) }
                                else { base.storeBytes(of: UInt8(v >> 2), toByteOffset: row * stride + x, as: UInt8.self) }
                            }
                        }
                    }
                    CVPixelBufferUnlockBaseAddress(source, [])
                    let status = VTPixelTransferSessionTransferImage(session!, from: source, to: target)
                    CVPixelBufferLockBaseAddress(target, .readOnly)
                    let l = CVPixelBufferGetBaseAddressOfPlane(target, 0)!.load(fromByteOffset: 90 * CVPixelBufferGetBytesPerRowOfPlane(target, 0) + 160, as: UInt8.self)
                    let c = CVPixelBufferGetBaseAddressOfPlane(target, 1)!, s = CVPixelBufferGetBytesPerRowOfPlane(target, 1)
                    line.append("\(y >> 2),\(cb >> 2),\(cr >> 2)>\(l),\(c.load(fromByteOffset: 45 * s + 160, as: UInt8.self)),\(c.load(fromByteOffset: 45 * s + 161, as: UInt8.self))\(status == 0 ? "" : " !\(status)")")
                    CVPixelBufferUnlockBaseAddress(target, .readOnly)
                }
                let tags = [kCVImageBufferColorPrimariesKey, kCVImageBufferTransferFunctionKey, kCVImageBufferYCbCrMatrixKey].map { CVBufferCopyAttachment(target, $0, nil) as? String ?? "-" }
                print("PROBE", name, format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ? 8 : 10, line.joined(separator: " "), tags)
            }
        }
    }
}
