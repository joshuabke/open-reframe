// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import PhotosUI
import ReframeCore
import SwiftUI

/// What the user picked, and where.
enum Pick {
    case photos(PhotosPickerItem)
    case file(URL)
}

/// One video on its way into the Library.
@MainActor @Observable
final class Importing {
    enum Place { case photos, iCloud, here }

    let pick: Pick
    /// The user's file name. Photos tells it only at the end.
    private(set) var name: String?
    private(set) var place: Place
    /// Nil if the system does not say how far it is.
    private(set) var fraction: Double?
    /// What Photos handed over. It is kept for another try, because it may have taken long to load.
    private var loaded: URL?
    /// The app was in the background since the last try began.
    private var wasInBackground = false

    init(_ pick: Pick) {
        self.pick = pick
        switch pick {
        case .photos: (place, fraction) = (.photos, 0)
        case .file(let url): (place, name) = (.here, url.lastPathComponent)
        }
    }

    /// Nobody will try again.
    func discard() {
        if let loaded { Inbox.remove(loaded) }
        loaded = nil
    }

    func enteredBackground() { wasInBackground = true }

    /// If it fails it can be called again. If it fails or is cancelled, the Library stays as it was.
    func run(into library: Library, targetRatio: TargetRatio) async throws -> ProjectFile {
        switch pick {
        case .photos(let item):
            if loaded == nil {
                loaded = try await reporting { try await PhotosVideo.load(item, progress: $0) } to: { self.fraction = $0 }.url
                name = loaded?.lastPathComponent
            }
            guard let loaded else { throw CocoaError(.fileNoSuchFile) }
            return try await create(from: loaded, in: library, targetRatio)
        case .file(let url):
            let isOpen = url.startAccessingSecurityScopedResource()
            defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
            let video = FilesVideo(url: url)
            if video.isInCloud { place = .iCloud }
            #if DEBUG
            try await TestHooks.stall { (place, fraction) = (.iCloud, $0) }
            #endif
            let file = try await video.fetch()
            return try await create(from: file, in: library, targetRatio)
        }
    }

    private func create(from video: URL, in library: Library, _ targetRatio: TargetRatio) async throws -> ProjectFile {
        let name = name ?? video.lastPathComponent
        var attempt = 0
        while true {
            attempt += 1
            // The first picture is decoded now. In the background iOS takes the decoder away. If that happens meanwhile,
            // no error says anything about the video, and it is tried again as soon as the app is back.
            while UIApplication.shared.applicationState == .background { try await Task.sleep(for: .milliseconds(200)) }
            wasInBackground = false
            do {
                #if DEBUG
                try TestHooks.takeDecoderAway()
                #endif
                return try await reporting {
                    try await library.create(from: video, name: name, targetRatio: targetRatio, progress: $0)
                } to: { self.fraction = $0 }
            } catch {
                let isAway = wasInBackground || UIApplication.shared.applicationState == .background
                guard !Task.isCancelled, !(error is LibraryError), attempt <= 3, isAway || error.isInterruption else { throw error }
                Logger.app.error("import, once more: \(error.logText, privacy: .public)")
                try await Task.sleep(for: .seconds(1))
            }
        }
    }
}

/// Runs work in the background and shows how far it is, ten times a second at most, however often the work says so. The
/// last value is always shown. If `show` throws, the work is cancelled.
@MainActor
func reporting<Value: Sendable, Result: Sendable>(
    _ work: @escaping @Sendable (@escaping @Sendable (Value) -> Void) async throws -> Result,
    to show: @MainActor (Value) async throws -> Void
) async throws -> Result {
    let (values, report) = AsyncStream.makeStream(of: Value.self, bufferingPolicy: .bufferingNewest(1))
    @Sendable nonisolated func run() async throws -> Result {
        defer { report.finish() }
        return try await work { report.yield($0) }
    }
    async let result = run()
    for await value in values {
        try await show(value)
        try? await Task.sleep(for: .milliseconds(100))
    }
    return try await result
}
