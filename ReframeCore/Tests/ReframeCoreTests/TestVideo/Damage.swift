// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// Overwrites the stored bytes of some pictures, counted in the order they are shown, with zeros.
func damage(_ url: URL, _ pictures: some Sequence<Int>) async throws {
    let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)[0]
    guard let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder() else { throw TestVideo.Failure(description: "no pictures") }
    var stored: [(start: CMTime, bytes: AVSampleCursorStorageRange)] = []
    repeat { stored.append((cursor.presentationTimeStamp, cursor.currentSampleStorageRange)) } while cursor.stepInDecodeOrder(byCount: 1) == 1
    stored.sort { $0.start < $1.start }
    let file = try FileHandle(forWritingTo: url)
    for picture in pictures {
        try file.seek(toOffset: UInt64(stored[picture].bytes.offset))
        try file.write(contentsOf: Data(count: Int(stored[picture].bytes.length)))
    }
    try file.close()
}

/// The pictures that need no other one, counted in the order they are shown.
func keyframes(_ url: URL) async throws -> [Int] {
    let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)[0]
    guard let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder() else { throw TestVideo.Failure(description: "no pictures") }
    var stored: [(start: CMTime, isKey: Bool)] = []
    repeat { stored.append((cursor.presentationTimeStamp, cursor.currentSampleSyncInfo.sampleIsFullSync.boolValue)) } while cursor.stepInDecodeOrder(byCount: 1) == 1
    stored.sort { $0.start < $1.start }
    return stored.indices.filter { stored[$0].isKey }
}
