// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreTransferable
import PhotosUI
import SwiftUI
import Synchronization

/// A video that Photos handed over. The file belongs to the app and has to be deleted by whoever loaded it.
struct PhotosVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        // The system deletes its file as soon as this returns.
        FileRepresentation(importedContentType: .movie) { PhotosVideo(url: try Inbox.take($0.file)) }
    }

    /// iOS fetches the video from iCloud first if it has to. There is no way to ask whether it does.
    static func load(_ item: PhotosPickerItem, progress: @escaping @Sendable (Double) -> Void) async throws -> PhotosVideo {
        let loading = Loading()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { loading.start(item, $0, progress) }
        } onCancel: {
            loading.cancel()
        }
    }

    /// Answers exactly once. Photos may still deliver after it was cancelled; then nobody wants the file any more.
    private final class Loading: Sendable {
        private struct State {
            var isCancelled = false
            var continuation: CheckedContinuation<PhotosVideo, any Error>?
            var progress: Progress?
            var observation: NSKeyValueObservation?
        }

        private let state = Mutex(State())

        func start(_ item: PhotosPickerItem, _ continuation: CheckedContinuation<PhotosVideo, any Error>, _ report: @escaping @Sendable (Double) -> Void) {
            let isCancelled = state.withLock {
                $0.continuation = continuation
                return $0.isCancelled
            }
            if isCancelled { return finish(.failure(CancellationError())) }
            let progress = item.loadTransferable(type: PhotosVideo.self) { result in
                self.finish(result.flatMap { video in video.map(Result.success) ?? .failure(CocoaError(.fileReadNoSuchFile)) })
            }
            let observation = progress.observe(\.fractionCompleted) { progress, _ in report(progress.fractionCompleted) }
            let isTooLate = state.withLock {
                ($0.progress, $0.observation) = (progress, observation)
                return $0.isCancelled
            }
            if isTooLate { progress.cancel() }
        }

        func cancel() {
            let progress = state.withLock {
                $0.isCancelled = true
                return $0.progress
            }
            progress?.cancel()
            finish(.failure(CancellationError()))
        }

        private func finish(_ result: Result<PhotosVideo, any Error>) {
            let continuation = state.withLock { state in
                defer { (state.continuation, state.observation) = (nil, nil) }
                return state.continuation
            }
            if let continuation {
                continuation.resume(with: result)
            } else if case .success(let video) = result {
                Inbox.remove(video.url)
            }
        }
    }
}

/// Where videos from Photos wait until the Library has its copy. Every start of the app has a new one.
enum Inbox {
    private static let folder = FileManager.default.temporaryDirectory.appending(path: "inbox-" + UUID().uuidString, directoryHint: .isDirectory)

    static func take(_ file: URL) throws -> URL {
        let own = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        // The name is only read again for display.
        let target = own.appending(path: file.lastPathComponent, directoryHint: .notDirectory)
        do {
            do { try FileManager.default.moveItem(at: file, to: target) } catch { try FileManager.default.copyItem(at: file, to: target) }
        } catch {
            try? FileManager.default.removeItem(at: own)
            throw error
        }
        return target
    }

    static func remove(_ file: URL) { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    /// What a crash left, also of the system's own copies.
    static func clear() {
        let folder = FileManager.default.temporaryDirectory
        for item in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where item.lastPathComponent != Self.folder.lastPathComponent {
            try? FileManager.default.removeItem(at: item)
        }
    }
}
