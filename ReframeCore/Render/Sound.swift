// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// Which sound of the Source goes into the film and how. The rules are in "Drawing and export" in docs/architecture.md.
struct SoundPlan: @unchecked Sendable {
    /// The Source, or a composition of it in which every channel has a name.
    let asset: AVAsset
    let tracks: [AVAssetTrack]
    /// The part of the Source that is exported, in the times of the asset.
    let times: CMTimeRange
    /// Set if the sound is copied as it is.
    let copied: CMFormatDescription?
    let sampleRate: Double
    let channels: Int

    /// What is heard, as it lies in the Source.
    private let heard: [(track: AVAssetTrack, formats: [CMFormatDescription])]

    var isCopied: Bool { copied != nil }

    /// Nil if there is nothing to hear in this part.
    init?(_ asset: AVURLAsset, _ times: CMTimeRange) async throws {
        var all: [(track: AVAssetTrack, isEnabled: Bool, formats: [CMFormatDescription], parts: [CMTimeMapping])] = []
        for track in try await asset.loadTracks(withMediaType: .audio) {
            let (isEnabled, formats, segments) = try await track.load(.isEnabled, .formatDescriptions, .segments)
            all.append((track, isEnabled, formats, segments.filter { !$0.isEmpty }.map(\.timeMapping)))
        }
        // What a player plays: all tracks that are switched on. A file with none switched on has a mistake in it.
        let enabled = all.filter(\.isEnabled)
        let heard = (enabled.isEmpty ? Array(all.prefix(1)) : enabled).filter { track in
            track.parts.contains { !$0.target.intersection(times).isEmpty }
        }
        guard let first = heard.first, let format = first.formats.first, let stream = format.audioStreamBasicDescription else { return nil }
        self.times = times
        self.heard = heard.map { ($0.track, $0.formats) }
        if heard.contains(where: { $0.formats.contains(where: \.hasNamelessChannels) }) {
            (self.asset, tracks) = try await Self.named(self.heard)
        } else {
            (self.asset, tracks) = (asset, heard.map(\.track))
        }

        let isAAC = [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2].contains(stream.mFormatID)
        let isWhole = first.parts.count == 1 && abs((first.parts[0].source.duration - first.parts[0].target.duration).seconds) < 0.01
        let isCopied = heard.count == 1 && first.formats.count == 1 && isAAC && isWhole && stream.mChannelsPerFrame <= 2 && !format.hasNamelessChannels
        copied = isCopied ? format : nil
        sampleRate = [44100, 48000].contains(stream.mSampleRate) ? stream.mSampleRate : 48000
        channels = heard.count == 1 && stream.mChannelsPerFrame == 1 ? 1 : 2
    }

    /// The system mixes channels by their names. It puts one without a name on the left side, or drops it.
    private static func named(_ tracks: [(AVAssetTrack, [CMFormatDescription])]) async throws -> (AVAsset, [AVAssetTrack]) {
        let composition = AVMutableComposition()
        var result: [AVAssetTrack] = []
        for (track, formats) in tracks {
            let range = try await track.load(.timeRange)
            result.append(try insert(track, formats, range, at: range.start, into: composition))
        }
        return (composition, result)
    }

    /// The same sound for the editor: every track that is heard, with names for its channels. Zero is the start of the
    /// part.
    func insert(into composition: AVMutableComposition) async throws {
        for (track, formats) in heard {
            let part = try await track.load(.timeRange).intersection(times)
            if !part.isEmpty { try Self.insert(track, formats, part, at: part.start - times.start, into: composition) }
        }
    }

    @discardableResult private static func insert(
        _ track: AVAssetTrack, _ formats: [CMFormatDescription], _ part: CMTimeRange, at start: CMTime, into composition: AVMutableComposition
    ) throws -> AVAssetTrack {
        guard let named = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.unreadableSound(nil)
        }
        try named.insertTimeRange(part, of: track, at: start)
        for format in formats { if let new = try format.named { named.replaceFormatDescription(format, with: new) } }
        return named
    }
}

/// Reads the sound and hands it to the writer. Not for more than one task.
final class SoundTrack {
    let input: AVAssetWriterInput
    private(set) var isFinished = false
    let reader: SoundReader
    private let zero: CMTime

    init(_ plan: SoundPlan) throws {
        zero = plan.times.start
        let output: AVAssetReaderOutput
        if let format = plan.copied {
            output = AVAssetReaderTrackOutput(track: plan.tracks[0], outputSettings: nil)
            input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
        } else {
            output = AVAssetReaderAudioMixOutput(audioTracks: plan.tracks, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: plan.sampleRate, AVNumberOfChannelsKey: plan.channels,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            ])
            input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: plan.sampleRate, AVNumberOfChannelsKey: plan.channels,
                AVEncoderBitRateKey: 96000 * plan.channels,
            ])
        }
        reader = try SoundReader(plan.asset, output, plan.times)
    }

    /// The writer takes the next piece.
    var isReady: Bool { !isFinished && input.isReadyForMoreMediaData }

    /// Hands over what the reader gave. The writer has to know at once that nothing more comes, or it waits for sound
    /// before it takes the next picture.
    func feed(_ sample: CMSampleBuffer?) throws -> Bool {
        guard let sample else {
            input.markAsFinished()
            isFinished = true
            return true
        }
        guard sample.numSamples > 0 else { return true }
        // Copied sound comes with the times of the media. Only the output time is one of the asset: that of the first
        // sample that is heard, behind those that are only there for the decoder.
        let start = sample.outputPresentationTimeStamp - sample.trimmedAtStart - zero
        let shift = start - sample.presentationTimeStamp
        let timings = try sample.sampleTimingInfos().map { timing in
            CMSampleTimingInfo(duration: timing.duration, presentationTimeStamp: timing.presentationTimeStamp + shift, decodeTimeStamp: .invalid)
        }
        // The writer names the reason when it is asked for the next picture.
        return input.append(try CMSampleBuffer(copying: sample, withNewTiming: timings))
    }
}

/// Runs the `AVAssetReader` of the sound on a queue of its own, because it can hang like the one of the pictures.
final class SoundReader: @unchecked Sendable {
    struct Piece: @unchecked Sendable {
        let sample: CMSampleBuffer
    }

    private let queue = DispatchQueue(label: "export.sound", qos: .userInitiated, autoreleaseFrequency: .workItem)
    private let reader: AVAssetReader
    private let output: AVAssetReaderOutput

    /// Called before a piece is fetched. For tests.
    @TaskLocal static var onFetch: (@Sendable () -> Void)?

    fileprivate init(_ asset: AVAsset, _ output: AVAssetReaderOutput, _ times: CMTimeRange) throws {
        (reader, self.output) = (try AVAssetReader(asset: asset), output)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ExportError.unreadableSound(nil) }
        reader.add(output)
        reader.timeRange = times
        guard reader.startReading() else { throw ExportError.unreadableSound(reader.error) }
    }

    deinit { reader.cancelReading() }

    /// The next piece, nil after the last one. If it hangs the export fails and can be started again.
    func next() async throws -> Piece? {
        let onFetch = Self.onFetch
        return try await queue.call(limit: ReaderHangs.limit) { [self] in
            onFetch?()
            if let sample = output.copyNextSampleBuffer() { return Piece(sample: sample) }
            guard reader.status == .completed else { throw ExportError.unreadableSound(reader.error) }
            return nil
        }
    }
}

extension CMSampleBuffer {
    fileprivate var trimmedAtStart: CMTime {
        guard let value = CMGetAttachment(self, key: kCMSampleBufferAttachmentKey_TrimDurationAtStart, attachmentModeOut: nil),
              CFGetTypeID(value) == CFDictionaryGetTypeID() else { return .zero }
        return CMTimeMakeFromDictionary((value as! CFDictionary))
    }
}

extension CMFormatDescription {
    /// The same sound with names for its channels. Nil if they have some.
    ///
    /// Cameras and recorders often write channels without saying what they are. One alone is heard on both sides, of
    /// several the first two are left and right.
    fileprivate var named: CMFormatDescription? {
        get throws {
            guard hasNamelessChannels, let stream = audioStreamBasicDescription else { return nil }
            let layout = switch stream.mChannelsPerFrame {
            case 1: ManagedAudioChannelLayout(tag: kAudioChannelLayoutTag_Mono)
            case 2: ManagedAudioChannelLayout(tag: kAudioChannelLayoutTag_Stereo)
            case let count: ManagedAudioChannelLayout(channelDescriptions: (0 ..< count).map { channel in
                let name = [kAudioChannelLabel_Left, kAudioChannelLabel_Right].dropFirst(Int(channel)).first ?? kAudioChannelLabel_Unused
                return AudioChannelDescription(mChannelLabel: name, mChannelFlags: [], mCoordinates: (0, 0, 0))
            })
            }
            var size = 0
            let cookie = CMAudioFormatDescriptionGetMagicCookie(self, sizeOut: &size).map { Data(bytes: $0, count: size) }
            return try CMFormatDescription(
                audioStreamBasicDescription: stream, layout: layout, magicCookie: cookie
            )
        }
    }

    fileprivate var hasNamelessChannels: Bool {
        guard let layout = audioChannelLayout else { return false }
        let family = layout.tag & 0xFFFF_0000
        if family == kAudioChannelLayoutTag_DiscreteInOrder || family == kAudioChannelLayoutTag_Unknown { return true }
        return layout.channelDescriptions.contains {
            $0.mChannelLabel == kAudioChannelLabel_Unknown || $0.mChannelLabel == kAudioChannelLabel_Discrete || $0.mChannelLabel >> 16 == 1
        }
    }
}
