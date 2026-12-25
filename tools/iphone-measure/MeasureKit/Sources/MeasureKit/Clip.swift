// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import VideoToolbox

/// One kind of test video.
public struct ClipSpec: Sendable, Hashable {
    public enum Codec: String, Sendable { case hevc, h264, proRes422HQ = "prores422hq" }
    public enum Chroma: String, Sendable { case c420 = "420", c422 = "422" }

    public var width: Int
    public var height: Int
    public var codec: Codec
    public var bits: Int
    public var chroma: Chroma
    /// Megabits per second at 25 pictures per second. ProRes sets its own, there it only serves the check for space.
    public var megabits: Int

    public init(_ width: Int, _ height: Int, _ codec: Codec, bits: Int, _ chroma: Chroma, megabits: Int) {
        self.width = width
        self.height = height
        self.codec = codec
        self.bits = bits
        self.chroma = chroma
        self.megabits = megabits
    }

    public static let rate: Int32 = 25

    public var id: String { "\(width)x\(height)-\(codec.rawValue)-\(bits)bit-\(chroma.rawValue)" }
    public var title: String {
        let name = switch codec {
        case .hevc: "HEVC"
        case .h264: "H.264"
        case .proRes422HQ: "ProRes 422 HQ"
        }
        return "\(width)x\(height) \(name), \(bits) Bit, \(chroma == .c420 ? "4:2:0" : "4:2:2")"
    }

    /// Every kind the iPhone is asked to encode and decode.
    public static let all: [ClipSpec] = [
        ClipSpec(5952, 3968, .hevc, bits: 8, .c420, megabits: 200),
        ClipSpec(5952, 3968, .hevc, bits: 10, .c420, megabits: 200),
        ClipSpec(5952, 3968, .hevc, bits: 10, .c422, megabits: 200),
        ClipSpec(7680, 4320, .hevc, bits: 8, .c420, megabits: 200),
        ClipSpec(7680, 4320, .hevc, bits: 10, .c420, megabits: 200),
        ClipSpec(7680, 4320, .hevc, bits: 10, .c422, megabits: 200),
        ClipSpec(3840, 2160, .hevc, bits: 8, .c420, megabits: 100),
        ClipSpec(3840, 2160, .hevc, bits: 10, .c420, megabits: 100),
        ClipSpec(3840, 2160, .h264, bits: 8, .c420, megabits: 100),
        ClipSpec(3840, 2160, .proRes422HQ, bits: 10, .c422, megabits: 740),
        ClipSpec(5952, 3968, .proRes422HQ, bits: 10, .c422, megabits: 2100),
    ]

    /// The kinds an iPhone may not be able to encode itself. The Mac makes them, run.sh copies them over.
    public static let madeElsewhere = all.filter { $0.codec == .hevc && ($0.chroma == .c422 || $0.width == 7680) }

    /// Source of the long run and of the test in the background.
    static let long = ClipSpec(3840, 2160, .hevc, bits: 10, .c420, megabits: 100)
    /// Source of the search for Cuts: as large as open gate recordings get.
    public static let search = ClipSpec(5760, 4320, .hevc, bits: 10, .c420, megabits: 200)
    static let proxy = ClipSpec(1920, 1080, .h264, bits: 8, .c420, megabits: 10)

    var codecType: CMVideoCodecType {
        switch codec {
        case .hevc: kCMVideoCodecType_HEVC
        case .h264: kCMVideoCodecType_H264
        case .proRes422HQ: kCMVideoCodecType_AppleProRes422HQ
        }
    }

    private var fileCodec: AVVideoCodecType {
        switch codec {
        case .hevc: .hevc
        case .h264: .h264
        case .proRes422HQ: .proRes422HQ
        }
    }

    var profile: String? {
        switch (codec, bits, chroma) {
        case (.hevc, 8, _): kVTProfileLevel_HEVC_Main_AutoLevel as String
        case (.hevc, _, .c420): kVTProfileLevel_HEVC_Main10_AutoLevel as String
        case (.hevc, _, .c422): kVTProfileLevel_HEVC_Main42210_AutoLevel as String
        case (.h264, _, _): AVVideoProfileLevelH264HighAutoLevel
        case (.proRes422HQ, _, _): nil
        }
    }

    /// Planar format with the depth and chroma of the video: what goes into the encoder and what the drawing wants.
    var pixelFormat: OSType { planarFormat(bits: bits, chroma: chroma) }

    func outputSettings(keyframeEvery: Int) -> [String: Any] {
        var settings: [String: Any] = [
            AVVideoCodecKey: fileCodec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
        if let profile {
            settings[AVVideoCompressionPropertiesKey] = [
                AVVideoAverageBitRateKey: megabits * 1_000_000,
                AVVideoProfileLevelKey: profile,
                AVVideoExpectedSourceFrameRateKey: Self.rate,
                AVVideoMaxKeyFrameIntervalKey: keyframeEvery,
            ] as [String: Any]
        }
        return settings
    }
}

func planarFormat(bits: Int, chroma: ClipSpec.Chroma) -> OSType {
    switch (bits > 8, chroma) {
    case (false, .c420): kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    case (true, .c420): kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
    case (false, .c422): kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange
    case (true, .c422): kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange
    }
}

func fourCC(_ code: OSType) -> String {
    let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
    guard bytes.allSatisfy({ (32...126).contains($0) }) else { return "\(code)" }
    return String(decoding: bytes, as: UTF8.self)
}

/// What a video file says about itself.
public struct ClipFacts: Sendable, Equatable {
    var codec: String
    var width: Int
    var height: Int
    /// Unknown for codecs whose header we do not read.
    var bits: Int?
    var chroma: ClipSpec.Chroma?

    public var text: String {
        var parts = ["\(codec) \(width)x\(height)"]
        if let bits { parts.append("\(bits) Bit") }
        if let chroma { parts.append(chroma == .c420 ? "4:2:0" : "4:2:2") }
        return parts.joined(separator: ", ")
    }

    init(_ format: CMFormatDescription) {
        let size = CMVideoFormatDescriptionGetDimensions(format)
        codec = fourCC(CMFormatDescriptionGetMediaSubType(format))
        width = Int(size.width)
        height = Int(size.height)
        let atoms = CMFormatDescriptionGetExtension(
            format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
        if let hvcC = atoms?["hvcC"] as? Data { (bits, chroma) = Self.readHVCC(hvcC) }
    }

    /// Depth and chroma from the decoder configuration of an HEVC track (ISO/IEC 14496-15).
    static func readHVCC(_ data: Data) -> (Int?, ClipSpec.Chroma?) {
        let bytes = [UInt8](data)
        guard bytes.count > 17 else { return (nil, nil) }
        let chroma: ClipSpec.Chroma? = switch bytes[16] & 3 {
        case 1: .c420
        case 2: .c422
        default: nil
        }
        return (Int(bytes[17] & 7) + 8, chroma)
    }

    /// Planar format with the depth and chroma of the video.
    var wantedFormat: OSType {
        let isProRes = codec.hasPrefix("ap")
        return planarFormat(bits: bits ?? (isProRes ? 10 : 8), chroma: chroma ?? (isProRes ? .c422 : .c420))
    }

    /// Whether the file is what was asked for. An encoder may quietly fall back to less.
    func matches(_ spec: ClipSpec) -> Bool {
        width == spec.width && height == spec.height
            && (bits == nil || bits == spec.bits) && (chroma == nil || chroma == spec.chroma)
    }
}
