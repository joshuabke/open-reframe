// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import os

/// Why something with the files of a Project failed. For the log and for the app, which has its own words for the user.
public enum LibraryError: Error {
    /// `needed` is only known before a copy starts.
    case diskFull(needed: Int64?)
    /// `project.json` is damaged, or it comes from a newer version of the app that this one does not understand.
    case unreadable(isNewer: Bool)
    case failed(any Error)

    init(_ error: any Error) {
        if let error = error as? LibraryError { self = error } else { self = error.isOutOfSpace ? .diskFull(needed: nil) : .failed(error) }
    }
}

/// All Projects on this iPhone. The app has exactly one Library.
public actor Library {
    /// Application Support/Projects.
    public static let standardFolder = URL.applicationSupportDirectory.appending(path: "Projects", directoryHint: .isDirectory)

    public struct Entry: Identifiable, Sendable {
        public enum Content: Sendable {
            case project(Project)
            /// It stays as it is and can only be deleted. The name is there if at least that can be read.
            case unreadable(name: String?, isNewer: Bool)
        }

        public let id: UUID
        public let folder: ProjectFolder
        public let content: Content
        /// Everything in the folder.
        public let bytes: Int64
        public let lastChange: Date
        public let hasExport: Bool
    }

    private static let logger = Logger(subsystem: "ReframeCore", category: "Library")

    private let url: URL
    /// Has to be free after the copy: for the first pieces of the Proxy, and iOS needs some room as well. The pass over
    /// the Source checks for itself what it needs beyond that.
    private let reserve: Int64
    private var isPrepared = false
    private var files: [UUID: ProjectFile] = [:]

    public init(folder: URL = Library.standardFolder) { self.init(folder: folder, reserve: 500_000_000) }

    init(folder: URL, reserve: Int64) {
        url = folder
        self.reserve = reserve
    }

    /// The last changed one first.
    public func entries() async throws -> [Entry] {
        try prepare()
        // The list shows what is on the disk, so changes on their way get there first. Without space they stay in memory.
        for file in files.values { try? await file.saved() }
        return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            .compactMap(entry).sorted { $0.lastChange > $1.lastChange }
    }

    /// The same Project always gives the same file.
    public func open(_ id: UUID) throws -> ProjectFile {
        try prepare()
        if let file = files[id] { return file }
        let folder = folder(id)
        let file = ProjectFile(id: id, folder: folder, project: try Self.read(folder), isNew: false)
        files[id] = file
        return file
    }

    /// Copies a video into a new Project. If this fails or its task is cancelled, nothing is left behind, not even after
    /// a crash.
    /// - Parameter video: the app has to have access to it until this returns.
    /// - Parameter name: the user's file name, only for display.
    /// - Parameter progress: share of the copy, 0 to 1. On the same volume there is nothing to wait for.
    /// - Throws: `SourceError` for a video that cannot be used, before anything is copied, `LibraryError` and
    ///   `CancellationError`.
    public func create(
        from video: URL, name: String, targetRatio: TargetRatio, progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> ProjectFile {
        try prepare()
        let source = try await Source(url: video)
        let timeline = Project.Timeline(
            rate: source.timeline.rate, isConstant: source.timeline.isConstant,
            length: source.timeline.length, zero: MediaTime(source.timeline.zero)
        )
        let project = Project(
            name: name, fileExtension: Self.fileExtension(of: video), source: source.facts, timeline: timeline, targetRatio: targetRatio
        )

        // Under this name it is no Project yet. The next start of the app deletes what a crash leaves.
        let id = UUID()
        let draft = ProjectFolder(url: url.appending(path: Self.draftPrefix + id.uuidString, directoryHint: .isDirectory))
        do {
            try FileManager.default.createDirectory(at: draft.url, withIntermediateDirectories: false)
            try await VideoCopy.make(of: video, at: draft.video(project.fileExtension), reserve: reserve, progress: progress)
            try await ProjectFile(id: id, folder: draft, project: project, isNew: true).saved()
            try Task.checkCancellation()
            try FileManager.default.moveItem(at: draft.url, to: folder(id).url)
        } catch {
            try? FileManager.default.removeItem(at: draft.url)
            throw error is CancellationError ? error : LibraryError(error)
        }
        let file = ProjectFile(id: id, folder: folder(id), project: project, isNew: false)
        files[id] = file
        return file
    }

    /// Deletes the whole folder. Whoever still writes into it, as the pass over the Source, has to be stopped before.
    public func delete(_ id: UUID) throws {
        try prepare()
        // With another name it is gone at once, even if the app is closed before every file is deleted.
        let doomed = url.appending(path: Self.doomedPrefix + UUID().uuidString, directoryHint: .isDirectory)
        do {
            try FileManager.default.moveItem(at: folder(id).url, to: doomed)
        } catch CocoaError.fileNoSuchFile {}
        files[id] = nil
        try? FileManager.default.removeItem(at: doomed)
    }

    // MARK: Folders

    private static let draftPrefix = ".new-"
    private static let doomedPrefix = ".deleted-"

    private func folder(_ id: UUID) -> ProjectFolder {
        ProjectFolder(url: url.appending(path: id.uuidString, directoryHint: .isDirectory))
    }

    /// Once, before anything else, so no import of this Library can be running yet.
    private func prepare() throws {
        guard !isPrepared else { return }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Counts for everything in it.
        var (folder, values) = (url, URLResourceValues())
        values.isExcludedFromBackup = true
        // Without this mark the backup gets larger, but that must not keep anybody from the videos.
        do { try folder.setResourceValues(values) } catch {
            let error = error as NSError
            Self.logger.error("not left out of the backup: \(error.domain, privacy: .public) \(error.code)")
        }
        for item in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        where [Self.draftPrefix, Self.doomedPrefix].contains(where: item.lastPathComponent.hasPrefix) {
            try? FileManager.default.removeItem(at: item)
        }
        isPrepared = true
    }

    private static func read(_ folder: ProjectFolder) throws -> Project {
        let data: Data
        do { data = try Data(contentsOf: folder.project) } catch { throw LibraryError.unreadable(isNewer: false) }
        do { return try Project(json: data) } catch {
            throw LibraryError.unreadable(isNewer: Remains(data)?.version ?? 0 > Project.formatVersion)
        }
    }

    /// What can still be said about a Project that cannot be read.
    private struct Remains: Decodable {
        var version: Int?
        var name: String?

        init?(_ data: Data) {
            guard let remains = try? JSONDecoder().decode(Remains.self, from: data) else { return nil }
            self = remains
        }

        enum CodingKeys: CodingKey { case version, name }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            version = try? values.decode(Int.self, forKey: .version)
            name = try? values.decode(String.self, forKey: .name)
        }
    }

    /// Nil for anything that is no folder of a Project.
    private func entry(_ item: URL) -> Entry? {
        guard let id = UUID(uuidString: item.lastPathComponent), id.uuidString == item.lastPathComponent else { return nil }
        let folder = folder(id)
        let content: Entry.Content
        if let file = files[id] {
            content = .project(file.project)
        } else {
            do { content = .project(try Self.read(folder)) } catch {
                let remains = (try? Data(contentsOf: folder.project)).flatMap(Remains.init)
                content = .unreadable(name: remains?.name, isNewer: remains?.version ?? 0 > Project.formatVersion)
            }
        }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let dates = [folder.project, folder.url].lazy.compactMap { try? $0.resourceValues(forKeys: keys).contentModificationDate }
        return Entry(
            id: id, folder: folder, content: content, bytes: Self.bytes(in: folder.url), lastChange: dates.first ?? .distantPast,
            hasExport: FileManager.default.fileExists(atPath: folder.export.path(percentEncoded: false))
        )
    }

    private static func bytes(in folder: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey]
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys)
        return (files?.compactMap { $0 as? URL } ?? []).reduce(0) {
            $0 + Int64((try? $1.resourceValues(forKeys: Set(keys)).totalFileAllocatedSize) ?? 0)
        }
    }

    /// AVFoundation goes by the extension. Only known ones, because it becomes part of a path.
    private static func fileExtension(of video: URL) -> String {
        let own = video.pathExtension.lowercased()
        return ["mov", "mp4", "m4v"].contains(own) ? own : "mov"
    }
}
