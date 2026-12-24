// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// What the file says about itself. Nothing here is an anchor: positions come from the Timeline.
public struct SourceFacts: Codable, Equatable, Sendable {
    /// Stored picture, before rotation and pixel aspect ratio.
    public var width: Int
    public var height: Int
    /// Width to height of one pixel.
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Clockwise turn for display: 0, 90, 180 or 270.
    public var rotation: Int
    /// The picture is flipped left to right before it is turned.
    public var isMirrored: Bool

    /// Four characters, "avc1", "hvc1", "apcn" …
    public var codec: String
    public var bitDepth: Int
    public var chroma: Chroma
    public var isFullRange: Bool
    public var colorPrimaries: String?
    public var transferFunction: String?
    public var yCbCrMatrix: String?
    /// Log curves have a name of their own here, and none in `transferFunction`.
    public var logTransferFunction: String?
    /// Where the colour samples of 4:2:0 and 4:2:2 lie. "Left" if the file does not say.
    public var chromaLocation: String?
    /// The first picture could be decoded on this device.
    public var isDecodable: Bool

    /// Duration of the asset with its edit list.
    public var duration: MediaTime
    /// Average rate as the file names it. The rate that counts is `Timeline.rate`.
    public var nominalRate: Double
    public var edits: [Edit]
    public var sound: Sound?

    public enum Chroma: String, Codable, Sendable { case half = "4:2:0", wide = "4:2:2", full = "4:4:4" }

    /// One entry of the edit list. Without `mediaStart` nothing is shown.
    public struct Edit: Codable, Equatable, Sendable {
        public var start: MediaTime
        public var duration: MediaTime
        public var mediaStart: MediaTime?
    }

    public struct Sound: Codable, Equatable, Sendable {
        public var codec: String
        public var sampleRate: Double
        public var channels: Int
        /// In the times of the asset, like `Timeline.zero`.
        public var start: MediaTime
        public var duration: MediaTime
    }

    /// Ratio of the displayed picture, `A` in the Crop formula.
    public var aspectRatio: Double {
        let stored = Double(width * pixelWidth) / Double(height * pixelHeight)
        return rotation % 180 == 0 ? stored : 1 / stored
    }

    /// Planes with the chroma and range of the file and its depth, 4:4:4 with 12 bit in planes of 16. This is how H.264
    /// and HEVC are decoded anyway. ProRes the decoder rearranges; whether every value survives that is not measured.
    public var pixelFormat: OSType {
        switch (bitDepth, chroma, isFullRange) {
        case (...8, .half, false): kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        case (...8, .half, true): kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        case (...8, .wide, false): kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange
        case (...8, .wide, true): kCVPixelFormatType_422YpCbCr8BiPlanarFullRange
        case (...8, .full, false): kCVPixelFormatType_444YpCbCr8BiPlanarVideoRange
        case (...8, .full, true): kCVPixelFormatType_444YpCbCr8BiPlanarFullRange
        case (_, .half, false): kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        case (_, .half, true): kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
        case (11..., .full, _): kCVPixelFormatType_444YpCbCr16BiPlanarVideoRange
        case (11..., .wide, _): kCVPixelFormatType_422YpCbCr16BiPlanarVideoRange
        case (_, .wide, false): kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange
        case (_, .wide, true): kCVPixelFormatType_422YpCbCr10BiPlanarFullRange
        case (_, .full, false): kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange
        case (_, .full, true): kCVPixelFormatType_444YpCbCr10BiPlanarFullRange
        }
    }

    init(asset: AVURLAsset, track: AVAssetTrack) async throws {
        let (formats, transform, nominalRate, segments) = try await track.load(
            .formatDescriptions, .preferredTransform, .nominalFrameRate, .segments
        )
        guard let format = formats.first else { throw SourceError.noPictures }
        let size = CMVideoFormatDescriptionGetDimensions(format)
        (width, height) = (Int(size.width), Int(size.height))
        guard width > 0, height > 0 else { throw SourceError.noPictures }

        let pixel = format.fact(kCMFormatDescriptionExtension_PixelAspectRatio) as? [CFString: Any]
        let across = pixel?[kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing] as? Int ?? 1
        let down = pixel?[kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing] as? Int ?? 1
        (pixelWidth, pixelHeight) = across > 0 && down > 0 ? (across, down) : (1, 1)

        isMirrored = transform.a * transform.d - transform.b * transform.c < 0
        // A flip comes first, so it turns the sign of the picture's horizontal axis.
        let sign: CGFloat = isMirrored ? -1 : 1
        let quarter = Int((atan2(sign * transform.b, sign * transform.a) / (.pi / 2)).rounded())
        rotation = (quarter + 4) % 4 * 90

        codec = CMFormatDescriptionGetMediaSubType(format).fourCharacters
        guard let found = format.depthAndChroma else { throw SourceError.unknownFormat(codec: codec) }
        (bitDepth, chroma) = found
        isFullRange = format.fact(kCMFormatDescriptionExtension_FullRangeVideo) as? Bool ?? false
        colorPrimaries = format.fact(kCMFormatDescriptionExtension_ColorPrimaries) as? String
        transferFunction = format.fact(kCMFormatDescriptionExtension_TransferFunction) as? String
        yCbCrMatrix = format.fact(kCMFormatDescriptionExtension_YCbCrMatrix) as? String
        logTransferFunction = format.fact(kCMFormatDescriptionExtension_LogTransferFunction) as? String
        chromaLocation = format.fact(kCMFormatDescriptionExtension_ChromaLocationTopField) as? String

        duration = MediaTime(try await asset.load(.duration))
        self.nominalRate = Double(nominalRate)
        edits = segments.map { segment in
            let mapping = segment.timeMapping
            return Edit(
                start: MediaTime(mapping.target.start),
                duration: MediaTime(mapping.target.duration),
                mediaStart: segment.isEmpty ? nil : MediaTime(mapping.source.start)
            )
        }
        sound = try await Sound(asset: asset)
        isDecodable = false
        // Not at zero: a pause at the beginning would be filled with black, which proves nothing.
        if let first = segments.first(where: { !$0.isEmpty }), try await track.load(.isDecodable) {
            let reader = PictureReader(asset: asset, track: track.trackID, start: first.timeMapping.target.start, pixelFormat: pixelFormat)
            do {
                isDecodable = try await reader.next() != nil
            } catch let error where !(error is CancellationError) {}
        }
    }
}

extension SourceFacts.Sound {
    /// The first sound track, or nil if there is none.
    init?(asset: AVAsset) async throws {
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let (formats, segments) = try await track.load(.formatDescriptions, .segments)
        let heard = segments.filter { !$0.isEmpty }.map(\.timeMapping.target)
        guard let format = formats.first, let first = heard.first, let last = heard.last,
              let stream = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee else { return nil }
        codec = CMFormatDescriptionGetMediaSubType(format).fourCharacters
        sampleRate = stream.mSampleRate
        channels = Int(stream.mChannelsPerFrame)
        start = MediaTime(first.start)
        duration = MediaTime(last.end - first.start)
    }
}

extension CMFormatDescription {
    fileprivate func fact(_ key: CFString) -> Any? { CMFormatDescriptionGetExtension(self, extensionKey: key) }

    /// Read from the decoder's configuration in the file. Nil for codecs that have none we know.
    fileprivate var depthAndChroma: (Int, SourceFacts.Chroma)? {
        let codec = CMFormatDescriptionGetMediaSubType(self)
        let atoms = fact(kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
        let chromas: [SourceFacts.Chroma] = [.half, .half, .wide, .full]
        if let hevc = (atoms?["hvcC"] as? Data).map([UInt8].init), hevc.count > 17 {
            return (Int(hevc[17] & 7) + 8, chromas[Int(hevc[16] & 3)])
        }
        if let avc = (atoms?["avcC"] as? Data).map([UInt8].init), avc.count > 6 {
            return Self.depthAndChroma(avcC: avc, chromas)
        }
        switch codec {
        case kCMVideoCodecType_AppleProRes4444, kCMVideoCodecType_AppleProRes4444XQ: return (12, .full)
        case kCMVideoCodecType_AppleProRes422, kCMVideoCodecType_AppleProRes422HQ,
             kCMVideoCodecType_AppleProRes422LT, kCMVideoCodecType_AppleProRes422Proxy: return (10, .wide)
        default: return nil
        }
    }

    /// Chroma and depth follow the parameter sets, but only in the High profiles, and not every program writes them.
    private static func depthAndChroma(avcC: [UInt8], _ chromas: [SourceFacts.Chroma]) -> (Int, SourceFacts.Chroma) {
        let profile = avcC[1]
        guard [100, 110, 122, 244].contains(profile) else { return (8, .half) }
        var position = 5
        for mask in [UInt8(31), UInt8(255)] {
            guard position < avcC.count else { break }
            let sets = avcC[position] & mask
            position += 1
            for _ in 0 ..< sets {
                guard position + 1 < avcC.count else { break }
                position += 2 + Int(avcC[position]) << 8 + Int(avcC[position + 1])
            }
        }
        if position + 1 < avcC.count {
            return (Int(avcC[position + 1] & 7) + 8, chromas[Int(avcC[position] & 3)])
        }
        return (profile == 100 ? 8 : 10, profile == 244 ? .full : profile == 122 ? .wide : .half)
    }
}

extension FourCharCode {
    var fourCharacters: String {
        String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: self >> $0) }, as: UTF8.self)
    }
}
