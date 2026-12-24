// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Synchronization

/// The files of one Project. Its folder has a random name; nothing in a path comes from the user.
public struct ProjectFolder: Hashable, Sendable {
    public let url: URL

    /// The Proxy and the state of the search for Cuts.
    public var proxy: URL { url.appending(path: "proxy", directoryHint: .isDirectory) }
    /// One picture per Shot.
    public var thumbs: URL { url.appending(path: "thumbs", directoryHint: .isDirectory) }
    /// The last finished export.
    public var export: URL { url.appending(path: "export.mp4", directoryHint: .notDirectory) }

    var project: URL { url.appending(path: "project.json", directoryHint: .notDirectory) }
    func video(_ fileExtension: String) -> URL { url.appending(path: "source.\(fileExtension)", directoryHint: .notDirectory) }
}

/// An open Project on the disk. A `Library` makes it and has only one for each Project, so all changes go through one
/// queue. A Project that cannot be read never gets one, so nothing overwrites it.
public final class ProjectFile: Identifiable, Sendable {
    public let id: UUID
    public let folder: ProjectFolder
    /// The app's copy of the video.
    public let video: URL

    private struct Content {
        var project: Project
        /// Changes so far, and how many of them are on the disk.
        var changes: Int
        var written: Int
    }

    private let content: Mutex<Content>
    private let queue = DispatchQueue(label: "project-file", qos: .userInitiated)

    /// - Parameter isNew: the Project is not on the disk yet.
    init(id: UUID, folder: ProjectFolder, project: Project, isNew: Bool) {
        self.id = id
        self.folder = folder
        video = folder.video(project.fileExtension)
        content = Mutex(Content(project: project, changes: isNew ? 1 : 0, written: 0))
    }

    /// The Project with its last change, even if that is not on the disk yet.
    public var project: Project { content.withLock(\.project) }

    /// Saves the change at once, in the background. The call returns immediately, also on the main actor. Changes are
    /// written in the order of the calls; one that is older than the next may be skipped.
    ///
    /// This replaces the whole Project. As long as a `ProjectEditor` is open, only its Project may be saved: whatever
    /// else changes, such as the end of the search for Cuts, goes through `ProjectEditor.update`. Otherwise the next
    /// edit writes over it.
    public func save(_ project: Project) {
        let isChange = content.withLock {
            guard $0.project != project else { return false }
            $0.project = project
            $0.changes += 1
            return true
        }
        // A failure is not lost: `saved` tries again and reports it.
        if isChange { queue.async { try? self.write() } }
    }

    /// Returns when every change so far is on the disk. Throws `LibraryError.diskFull` and the like. The change is then
    /// kept in memory and written with the next one or the next call. The file on the disk is still the last good one.
    public func saved() async throws {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try self.write() }) }
        }
    }

    /// Only on the queue.
    private func write() throws {
        let content = content.withLock { $0 }
        guard content.written < content.changes else { return }
        try Self.replace(folder.project, with: try content.project.json())
        self.content.withLock { $0.written = content.changes }
    }

    /// The old file stays until the new one is completely on the disk. A crash in between leaves a draft, which is
    /// never read.
    private static func replace(_ url: URL, with data: Data) throws {
        let draft = url.deletingLastPathComponent().appending(path: "project.draft.json", directoryHint: .notDirectory)
        do {
            try data.write(to: draft)
            let file = try FileHandle(forWritingTo: draft)
            try file.synchronize()
            try file.close()
            guard rename(draft.path(percentEncoded: false), url.path(percentEncoded: false)) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            try? FileManager.default.removeItem(at: draft)
            throw LibraryError(error)
        }
    }
}
