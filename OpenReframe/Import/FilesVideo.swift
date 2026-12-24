// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// A video picked in Files. It is read where it is, so a large one on a drive is copied only once.
struct FilesVideo {
    let url: URL

    /// Still in iCloud Drive, not on the iPhone.
    var isInCloud: Bool {
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        return values?.ubiquitousItemDownloadingStatus == .notDownloaded
    }

    /// Returns when the file is on the iPhone, and where. The provider of the file loads it; how far it is iOS tells
    /// only apps with a folder of their own in iCloud.
    func fetch() async throws -> URL {
        // Both may be used from any thread, the system just does not say so to the compiler.
        nonisolated(unsafe) let coordinator = NSFileCoordinator()
        nonisolated(unsafe) let intent = NSFileAccessIntent.readingIntent(with: url, options: .withoutChanges)
        do {
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                    coordinator.coordinate(with: [intent], queue: OperationQueue()) { error in
                        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                    }
                }
            } onCancel: {
                coordinator.cancel()
            }
        } catch {
            try Task.checkCancellation()
            throw error
        }
        return intent.url
    }
}
