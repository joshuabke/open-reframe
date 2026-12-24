// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// Puts parts of a video one behind the other in the edit list, without touching the pictures. It can leave a pause and
/// play the first part at another speed.
func splice(_ url: URL, _ parts: [CMTimeRange], timescale: Int32? = nil, pause: CMTime? = nil, at: CMTime = .zero, firstPartLasts: CMTime? = nil, to target: URL) async throws {
    let source = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    let track = try await source.loadTracks(withMediaType: .video)[0]
    let movie = try AVMutableMovie(settingsFrom: nil, options: nil)
    let own = try await track.load(.naturalTimeScale)
    movie.timescale = timescale ?? own
    movie.defaultMediaDataStorage = AVMediaDataStorage(url: target)
    guard let copy = movie.addMutableTrack(withMediaType: .video, copySettingsFrom: track) else {
        throw TestVideo.Failure(description: "no track")
    }
    for part in parts {
        try copy.insertTimeRange(part, of: track, at: copy.timeRange.end.isNumeric ? copy.timeRange.end : .zero, copySampleData: true)
    }
    if let firstPartLasts { copy.scaleTimeRange(CMTimeRange(start: .zero, duration: parts[0].duration), toDuration: firstPartLasts) }
    if let pause { copy.insertEmptyTimeRange(CMTimeRange(start: at, duration: pause)) }
    try movie.writeHeader(to: target, fileType: .mov, options: .addMovieHeaderToDestination)
}
