// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Testing
@testable import ReframeCore

private var files: FileManager { .default }

extension URL {
    fileprivate var items: [String] { get throws { try files.contentsOfDirectory(atPath: path(percentEncoded: false)).sorted() } }
    fileprivate var isThere: Bool { files.fileExists(atPath: path(percentEncoded: false)) }
}

extension Library.Entry {
    fileprivate var project: Project? { if case .project(let project) = content { project } else { nil } }
}

/// A Library in a folder of its own and a video of 30 pictures.
private func withLibrary(_ body: (Library, _ folder: URL, _ video: URL) async throws -> Void) async throws {
    try await TestVideo.constant((25, 1), timescale: 600, count: 30).use { video in
        try await withTemporaryFolder { folder in
            let projects = folder.appending(path: "Projects", directoryHint: .isDirectory)
            try await body(Library(folder: projects), projects, video)
        }
    }
}

extension Library {
    /// Cancels the copy as soon as it reports progress. It has a task of its own: otherwise the test itself would be
    /// cancelled, and one that stops half way does not count as failed.
    fileprivate func createCancelled(from video: URL) async -> Result<ProjectFile, any Error> {
        await Task {
            try await create(from: video, name: "Film.mov", targetRatio: .portrait) { _ in withUnsafeCurrentTask { $0?.cancel() } }
        }.result
    }
}

/// A small volume of its own. Nothing can be cloned onto it, and it is soon full.
private func withSmallVolume(megabytes: Int, _ body: (URL) async throws -> Void) async throws {
    func hdiutil(_ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/hdiutil")
        process.arguments = arguments + ["-quiet"]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "hdiutil \(arguments[0])")
    }
    try await withTemporaryFolder { folder in
        let (image, volume) = (folder.appending(path: "small.dmg"), folder.appending(path: "volume", directoryHint: .isDirectory))
        try hdiutil("create", "-size", "\(megabytes)m", "-fs", "HFS+", "-volname", "small", image.path)
        try hdiutil("attach", image.path, "-nobrowse", "-mountpoint", volume.path)
        do { try await body(volume) } catch {
            try? hdiutil("detach", volume.path, "-force")
            throw error
        }
        try hdiutil("detach", volume.path, "-force")
    }
}

@Suite(.serialized) struct LibraryTests {
    // MARK: Creating

    @Test func aVideoBecomesAProject() async throws {
        try await withLibrary { library, folder, video in
            let file = try await library.create(from: video, name: "Film.mov", targetRatio: .portrait)
            #expect(try folder.items == [file.id.uuidString])
            #expect(try file.folder.url.items == ["project.json", "source.mov"])
            #expect(files.contentsEqual(atPath: file.video.path, andPath: video.path))
            #expect(video.isThere)
            #expect(file.project.timeline.length == 30 && file.project.timeline.rate == FrameRate(25))
            #expect(file.project.state == .searchingForCuts && file.project.range == 0 ..< 30)
            // The copy is a Source of its own.
            #expect(try await Source(url: file.video, rate: file.project.timeline.rate).facts == file.project.source)

            #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
            let entry = try #require(try await library.entries().first)
            #expect(entry.id == file.id && entry.project == file.project && !entry.hasExport)
            let size = try #require(try video.resourceValues(forKeys: [.fileSizeKey]).fileSize)
            #expect(entry.bytes >= size && entry.bytes < size + 100_000)
            #expect(abs(entry.lastChange.timeIntervalSinceNow) < 60)
            try Data().write(to: file.folder.export)
            #expect(try await library.entries().first?.hasExport == true)
        }
    }

    static let names = [
        #"a "quoted" 'name'.mov"#, "24/12: Fest/../../x.mov", "🎻👩‍👩‍👧 é e\u{301}.mov", String(repeating: "ä", count: 300) + ".mov", "", "\n\0.mov",
    ]

    @Test(arguments: names.indices) func theNameIsOnlyForDisplay(_ index: Int) async throws {
        let name = Self.names[index]
        try await withLibrary { library, folder, video in
            let id = try await library.create(from: video, name: name, targetRatio: .portrait).id
            #expect(try folder.items == [id.uuidString])
            #expect(try folder.appending(path: id.uuidString).items == ["project.json", "source.mov"])
            #expect(try await Library(folder: folder).open(id).project.name == name)
        }
    }

    @Test func aFileThatIsNoVideoLeavesNothing() async throws {
        try await withLibrary { library, folder, video in
            let text = video.deletingLastPathComponent().appending(path: "text.mov")
            try Data("no video".utf8).write(to: text)
            await #expect(throws: (any Error).self) { try await library.create(from: text, name: "text.mov", targetRatio: .portrait) }
            #expect(try folder.items == [])
        }
    }

    @Test func cancellingLeavesNothing() async throws {
        try await withLibrary { library, folder, video in
            let result = await library.createCancelled(from: video)
            #expect(throws: CancellationError.self) { try result.get() }
            #expect(!Task.isCancelled)
            let left = try folder.items
            #expect(left == [])
        }
    }

    /// A real copy, because a volume cannot clone from another one.
    @Test func copyingToAnotherVolume() async throws {
        try await withLibrary { _, _, video in
            try await withSmallVolume(megabytes: 8) { volume in
                let folder = volume.appending(path: "Projects", directoryHint: .isDirectory)
                let result = await Library(folder: folder, reserve: 0).createCancelled(from: video)
                #expect(throws: CancellationError.self) { try result.get() }
                #expect(try folder.items == [])

                // With all the free space as reserve there is no room for the video itself.
                let free = Int64(try #require(try volume.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity))
                let size = Int64(try #require(try video.resourceValues(forKeys: [.fileSizeKey]).fileSize))
                do {
                    _ = try await Library(folder: folder, reserve: free).create(from: video, name: "Film.mov", targetRatio: .portrait)
                    Issue.record("it does not fit: \(size) bytes, \(free) free")
                } catch LibraryError.diskFull(let needed) {
                    #expect(needed == free + size)
                }
                #expect(try folder.items == [])

                let file = try await Library(folder: folder, reserve: 0).create(from: video, name: "Film.mov", targetRatio: .portrait)
                #expect(files.contentsEqual(atPath: file.video.path, andPath: video.path))
            }
        }
    }

    @Test func aCopyStopsAtOnceWhenCancelled() async throws {
        try await withTemporaryFolder { folder in
            // More than one part.
            let large = folder.appending(path: "large.mov")
            try Data(count: 6_000_000).write(to: large)
            try await withSmallVolume(megabytes: 8) { volume in
                let target = volume.appending(path: "source.mov")
                let result = await Task {
                    try await VideoCopy.make(of: large, at: target, reserve: 0) { _ in withUnsafeCurrentTask { $0?.cancel() } }
                }.result
                #expect(throws: CancellationError.self) { try result.get() }
                let copied = try #require(try target.resourceValues(forKeys: [.fileSizeKey]).fileSize)
                #expect(copied > 0 && copied < 6_000_000)
            }
        }
    }

    @Test func anAlmostFullDiskIsRefusedEvenForAClone() async throws {
        try await withLibrary { _, folder, video in
            do {
                _ = try await Library(folder: folder, reserve: .max / 2).create(from: video, name: "Film.mov", targetRatio: .portrait)
                Issue.record("there cannot be that much room")
            } catch LibraryError.diskFull(let needed) {
                #expect(needed ?? 0 >= .max / 2)
            }
            #expect(try folder.items == [])
        }
    }

    @Test func aFolderThatCannotBeMarkedForTheBackupIsStillListed() async throws {
        try await withLibrary { library, folder, video in
            let file = try await library.create(from: video, name: "Film.mov", targetRatio: .portrait)
            let locked = folder.deletingLastPathComponent().appending(path: "Locked", directoryHint: .isDirectory)
            try files.createDirectory(at: locked, withIntermediateDirectories: false)
            try files.copyItem(at: file.folder.url, to: locked.appending(path: file.id.uuidString))
            try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
            defer { try? files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
            #expect(try await Library(folder: locked).entries().map(\.id) == [file.id])
        }
    }

    @Test func theNextStartCleansUpAfterACrash() async throws {
        try await withLibrary { library, folder, video in
            let id = try await library.create(from: video, name: "Film.mov", targetRatio: .portrait).id
            for name in [".new-\(UUID().uuidString)", ".deleted-\(UUID().uuidString)"] {
                let left = folder.appending(path: name, directoryHint: .isDirectory)
                try files.createDirectory(at: left, withIntermediateDirectories: false)
                try Data(count: 1000).write(to: left.appending(path: "source.mov"))
            }
            #expect(try await Library(folder: folder).entries().map(\.id) == [id])
            #expect(try folder.items == [id.uuidString])
        }
    }

    // MARK: Saving

    @Test func theLastChangeIsOnTheDisk() async throws {
        try await withLibrary { library, folder, video in
            let file = try await library.create(from: video, name: "Film.mov", targetRatio: .portrait)
            var editor = ProjectEditor(file.project)
            editor.update { $0.finishSearch(cuts: [10, 20]) }
            for number in 0 ..< 300 {
                editor.edit { $0.zoomed(1, to: 1.1 + 0.001 * Double(number)) }
                file.save(editor.project)
            }
            #expect(file.project == editor.project)
            try await file.saved()
            #expect(try Project(json: Data(contentsOf: file.folder.project)) == editor.project)
            #expect(try file.folder.url.items == ["project.json", "source.mov"])
            #expect(try await Library(folder: folder).open(file.id).project == editor.project)
        }
    }

    @Test func aCrashWhileWritingKeepsTheLastState() async throws {
        try await withLibrary { library, folder, video in
            let file = try await library.create(from: video, name: "Film.mov", targetRatio: .portrait)
            let draft = file.folder.url.appending(path: "project.draft.json")
            try Data(contentsOf: file.folder.project).prefix(100).write(to: draft)
            let next = try await Library(folder: folder).open(file.id)
            #expect(next.project == file.project)
            var project = next.project
            project.finishSearch(cuts: [10])
            next.save(project)
            try await next.saved()
            #expect(try Project(json: Data(contentsOf: file.folder.project)) == project)
            #expect(!draft.isThere)
        }
    }

    @Test func aFullDiskKeepsTheLastFileAndTheChange() async throws {
        try await withLibrary { _, _, video in
            try await withSmallVolume(megabytes: 8) { volume in
                let library = Library(folder: volume.appending(path: "Projects", directoryHint: .isDirectory), reserve: 0)
                let file = try await library.create(from: video, name: "Film.mov", targetRatio: .portrait)
                let before = try Data(contentsOf: file.folder.project)

                let filler = volume.appending(path: "filler")
                try Data().write(to: filler)
                let handle = try FileHandle(forWritingTo: filler)
                for size in [1 << 20, 1 << 14, 1 << 9] { while (try? handle.write(contentsOf: Data(count: size))) != nil {} }
                try? handle.close()

                var project = file.project
                project.name = String(repeating: "x", count: 1_000_000)
                file.save(project)
                do {
                    try await file.saved()
                    Issue.record("it does not fit")
                } catch LibraryError.diskFull {}
                #expect(try Data(contentsOf: file.folder.project) == before)
                #expect(try file.folder.url.items == ["project.json", "source.mov"])
                #expect(file.project == project)

                try files.removeItem(at: filler)
                try await file.saved()
                #expect(try Project(json: Data(contentsOf: file.folder.project)) == project)
            }
        }
    }

    // MARK: Files that cannot be read

    @Test func anUnreadableFileIsListedAndNeverOverwritten() async throws {
        try await withLibrary { library, folder, video in
            let good = try await library.create(from: video, name: "Good.mov", targetRatio: .portrait)
            let contents = [
                Data(), Data("{".utf8), Data(#"{"version": 1, "name": "Half.mov"}"#.utf8), Data(#"{"version": 99, "name": "New.mov"}"#.utf8),
            ]
            var ids: [UUID] = []
            for content in contents {
                let id = UUID()
                try files.createDirectory(at: folder.appending(path: id.uuidString), withIntermediateDirectories: false)
                try content.write(to: folder.appending(path: "\(id.uuidString)/project.json"))
                ids.append(id)
            }
            // Nothing of ours.
            try files.createDirectory(at: folder.appending(path: "other"), withIntermediateDirectories: false)

            let next = Library(folder: folder)
            let entries = try await next.entries()
            #expect(Set(entries.map(\.id)) == Set(ids + [good.id]))
            let states = ids.map { id in
                if case .unreadable(let name, let isNewer)? = entries.first(where: { $0.id == id })?.content { "\(name ?? "-") \(isNewer)" } else { "readable" }
            }
            #expect(states == ["- false", "- false", "Half.mov false", "New.mov true"])
            for (id, content) in zip(ids, contents) {
                do {
                    _ = try await next.open(id)
                    Issue.record("it cannot be read")
                } catch LibraryError.unreadable {}
                #expect(try Data(contentsOf: folder.appending(path: "\(id.uuidString)/project.json")) == content)
            }
            // It can still be deleted.
            try await next.delete(ids[0])
            #expect(try await next.entries().count == 4)
        }
    }

    // MARK: Opening and deleting

    @Test func deletingRemovesTheWholeFolder() async throws {
        try await withLibrary { library, folder, video in
            let first = try await library.create(from: video, name: "1.mov", targetRatio: .portrait)
            let second = try await library.create(from: video, name: "2.mov", targetRatio: .portrait)
            try files.createDirectory(at: first.folder.proxy, withIntermediateDirectories: false)
            try Data(count: 10).write(to: first.folder.proxy.appending(path: "0000.mov"))
            try await library.delete(first.id)
            // A change that comes too late brings nothing back.
            var project = first.project
            project.finishSearch(cuts: [10])
            first.save(project)
            await #expect(throws: LibraryError.self) { try await first.saved() }
            #expect(try folder.items == [second.id.uuidString])
            #expect(video.isThere)
            try await library.delete(first.id)
            await #expect(throws: LibraryError.self) { try await library.open(first.id) }
        }
    }

    @Test func aProjectHasOneFile() async throws {
        try await withLibrary { library, _, video in
            let created = try await library.create(from: video, name: "1.mov", targetRatio: .portrait)
            var project = created.project
            project.finishSearch(cuts: [10])
            created.save(project)
            // Opened again before the change is written.
            let opened = try await library.open(created.id)
            #expect(opened === created && opened.project == project)
            #expect(try await library.entries().first?.project == project)
        }
    }

    @Test func theLastChangedProjectComesFirst() async throws {
        try await withLibrary { library, _, video in
            let first = try await library.create(from: video, name: "1.mov", targetRatio: .portrait)
            let second = try await library.create(from: video, name: "2.mov", targetRatio: .portrait)
            try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -50)], ofItemAtPath: first.folder.project.path)
            #expect(try await library.entries().map(\.id) == [second.id, first.id])
            try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -100)], ofItemAtPath: second.folder.project.path)
            #expect(try await library.entries().map(\.id) == [first.id, second.id])
        }
    }
}
