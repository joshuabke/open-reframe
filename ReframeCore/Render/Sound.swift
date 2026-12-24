// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// Which sound of the Source goes into the film and how. The rules are in "Drawing and export" in docs/architecture.md.
struct SoundPlan: @unchecked Sendable {
    let asset: AVURLAsset
    let tracks: [AVAssetTrack]
    /// The part of the Source that is exported, in the times of the asset.
    let times: CMTimeRange
    /// Set if the sound is copied as it is.
    let copied: CMFormatDescription?
    let sampleRate: Double
    let channels: Int
    /// The system mixes channels that have a name, left or centre, into two. From others it takes nothing.
    let hasNamelessChannels: Bool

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
        (self.asset, self.times, tracks) = (asset, times, heard.map(\.track))

        let isAAC = [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2].contains(stream.mFormatID)
        let isWhole = first.parts.count == 1 && abs((first.parts[0].source.duration - first.parts[0].target.duration).seconds) < 0.01
        copied = heard.count == 1 && first.formats.count == 1 && isAAC && isWhole && stream.mChannelsPerFrame <= 2 ? format : nil
        sampleRate = [44100, 48000].contains(stream.mSampleRate) ? stream.mSampleRate : 48000
        channels = heard.count == 1 && stream.mChannelsPerFrame == 1 ? 1 : 2
        hasNamelessChannels = heard.contains { $0.formats.contains(where: \.hasNamelessChannels) }
    }
}

/// Reads the sound and hands it to the writer. Not for more than one task.
final class SoundTrack {
    let input: AVAssetWriterInput
    private(set) var isFinished = false
    private let reader: AVAssetReader
    private let output: AVAssetReaderOutput
    private let zero: CMTime

    init(_ plan: SoundPlan) throws {
        zero = plan.times.start
        reader = try AVAssetReader(asset: plan.asset)
        if let format = plan.copied {
            output = AVAssetReaderTrackOutput(track: plan.tracks[0], outputSettings: nil)
            input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
        } else {
            var read: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: plan.sampleRate, AVNumberOfChannelsKey: plan.channels,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            ]
            if plan.hasNamelessChannels, plan.channels == 2 {
                var layout = AudioChannelLayout()
                layout.mChannelLayoutTag = kAudioChannelLayoutTag_DiscreteInOrder | 2
                read[AVChannelLayoutKey] = Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size)
            }
            output = AVAssetReaderAudioMixOutput(audioTracks: plan.tracks, audioSettings: read)
            input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: plan.sampleRate, AVNumberOfChannelsKey: plan.channels,
                AVEncoderBitRateKey: 96000 * plan.channels,
            ])
        }
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ExportError.unreadableSound(nil) }
        reader.add(output)
        reader.timeRange = plan.times
        guard reader.startReading() else { throw ExportError.unreadableSound(reader.error) }
    }

    deinit { reader.cancelReading() }

    /// Hands over the next piece if the writer takes it. The writer has to know at once that nothing more comes, or it
    /// waits for sound before it takes the next picture.
    func feed() throws -> Bool {
        guard !isFinished, input.isReadyForMoreMediaData else { return false }
        guard let sample = output.copyNextSampleBuffer() else {
            guard reader.status == .completed else { throw ExportError.unreadableSound(reader.error) }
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

extension CMSampleBuffer {
    fileprivate var trimmedAtStart: CMTime {
        guard let value = CMGetAttachment(self, key: kCMSampleBufferAttachmentKey_TrimDurationAtStart, attachmentModeOut: nil),
              CFGetTypeID(value) == CFDictionaryGetTypeID() else { return .zero }
        return CMTimeMakeFromDictionary((value as! CFDictionary))
    }
}

extension CMFormatDescription {
    /// Cameras and recorders often write channels without saying what they are.
    fileprivate var hasNamelessChannels: Bool {
        guard let layout = audioChannelLayout else { return false }
        let family = layout.tag & 0xFFFF_0000
        if family == kAudioChannelLayoutTag_DiscreteInOrder || family == kAudioChannelLayoutTag_Unknown { return true }
        return layout.channelDescriptions.contains {
            $0.mChannelLabel == kAudioChannelLabel_Unknown || $0.mChannelLabel == kAudioChannelLabel_Discrete || $0.mChannelLabel >> 16 == 1
        }
    }
}
