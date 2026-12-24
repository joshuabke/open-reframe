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
        var times = plan.times
        reader = try AVAssetReader(asset: plan.asset)
        if let format = plan.copied {
            output = AVAssetReaderTrackOutput(track: plan.tracks[0], outputSettings: nil)
            input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
            // A packet can only be decoded with the one before it. The film has it too, and does not play it.
            if let stream = format.audioStreamBasicDescription, stream.mSampleRate > 0 {
                let packet = CMTime(value: Int64(max(1024, stream.mFramesPerPacket)), timescale: Int32(stream.mSampleRate))
                times = CMTimeRange(start: CMTimeMaximum(.zero, times.start - packet), end: times.end)
            }
        } else {
            let sound: [String: Any] = [AVSampleRateKey: plan.sampleRate, AVNumberOfChannelsKey: plan.channels]
            output = AVAssetReaderAudioMixOutput(audioTracks: plan.tracks, audioSettings: sound.merging([
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            ]) { $1 })
            input = AVAssetWriterInput(mediaType: .audio, outputSettings: sound.merging([
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVEncoderBitRateKey: 96000 * plan.channels,
            ]) { $1 })
        }
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ExportError.unreadableSound(nil) }
        reader.add(output)
        reader.timeRange = times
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
        let timings = try sample.sampleTimingInfos().map { timing in
            var timing = timing
            timing.presentationTimeStamp = timing.presentationTimeStamp - zero
            if timing.decodeTimeStamp.isNumeric { timing.decodeTimeStamp = timing.decodeTimeStamp - zero }
            return timing
        }
        // The writer names the reason when it is asked for the next picture.
        return input.append(try CMSampleBuffer(copying: sample, withNewTiming: timings))
    }
}
