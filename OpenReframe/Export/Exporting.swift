// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import OSLog
import Photos
import ReframeCore
import SwiftUI

/// The export of an open Project, from the choice of size and file to the finished film.
@MainActor @Observable
final class Exporting {
    enum Step { case choice, running, interrupted, problem(Problem), done(Film) }

    /// A finished film, as it lies on the disk.
    struct Film: Equatable {
        let url: URL
        let width: Int
        let height: Int
        let codec: Export.Codec
        let bytes: Int64

        /// Nil if there is none.
        nonisolated init?(at url: URL) async {
            guard let bytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
                  let format = try? await track.load(.formatDescriptions).first else { return nil }
            (self.url, self.bytes) = (url, Int64(bytes))
            (width, height) = (Int(format.dimensions.width), Int(format.dimensions.height))
            codec = format.mediaSubType == .h264 ? .h264 : .hevc
        }
    }

    enum Saving { case not, now, done, refused, failed }

    let project: OpenProject
    var size = Export.Size.social
    var codec = Export.Codec.h264
    private(set) var step = Step.choice
    /// Of the last export, also if the Shots were changed since then.
    private(set) var last: Film?
    /// Frames that are finished.
    private(set) var done = 0
    private(set) var secondsLeft: Double?
    /// Of the film that is there now.
    var saving = Saving.not

    private let url: URL
    private var work: Task<Void, Never>?
    private var isInterrupted = false
    /// Goes up with every film that is made or deleted, so that nothing is said about the wrong one.
    private var filmNumber = 0
    /// The film on screen was made just now.
    private(set) var isNew = false

    init(_ project: OpenProject, to url: URL) {
        (self.project, self.url) = (project, url)
        Task { last = await Film(at: url) }
    }

    var isRunning: Bool { if case .running = step { true } else { false } }

    /// H.264 has a largest size.
    var codecThatFits: Export.Codec { project.project.film(size).fitsH264 ? codec : .hevc }

    /// Shots with fewer pixels than the film.
    var softShots: [Int] {
        let project = project.project, width = project.film(size).width
        return project.shots.indices.filter { project.pixelsAcross(project.shots[$0]) < width }
    }

    // MARK: Work

    func start() {
        guard !isRunning else { return }
        (step, done, secondsLeft, isInterrupted) = (.running, 0, nil, false)
        let before = work
        work = Task {
            await before?.value
            do {
                let project = project.project
                let export = try await Export(self.project.openSource(), project, size: size, codec: codec)
                let (url, start) = (url, ContinuousClock.now)
                _ = try await reporting { show in
                    try await export.run(to: url) { frames in
                        show(frames)
                        #if DEBUG
                        TestHooks.holdExport(after: frames)
                        #endif
                    }
                } to: { frames in
                    done = frames
                    let elapsed = (ContinuousClock.now - start) / .seconds(1)
                    // In the first seconds nobody knows how fast it will be.
                    secondsLeft = elapsed > 4 ? elapsed / Double(frames) * Double(project.range.count - frames) : nil
                }
                (saving, isNew) = (.not, true)
                filmNumber += 1
                last = await Film(at: url)
                step = last.map(Step.done) ?? .problem(Problem(exporting: CocoaError(.fileReadUnknown)))
            } catch {
                // Not even an unknown error says anything about the video in the background, and `interrupt` may still
                // be on its way.
                if isInterrupted || UIApplication.shared.applicationState != .active || !Task.isCancelled && error.isInterruption {
                    return step = .interrupted
                }
                guard !Task.isCancelled else { return step = .choice }
                Logger.app.error("export: \(error.logText, privacy: .public)")
                step = .problem(Problem(exporting: error))
            }
        }
    }

    func cancel() { work?.cancel() }

    /// iOS takes away the GPU and the encoder in the background.
    func interrupt() {
        guard isRunning else { return }
        isInterrupted = true
        work?.cancel()
    }

    /// Returns when nothing is written any more.
    func ended() async { await work?.value }

    func showChoice() { step = .choice }
    func showLast() { if let last { (step, isNew) = (.done(last), false) } }

    func delete() {
        do { try FileManager.default.removeItem(at: url) } catch { Logger.app.error("delete export: \(error.logText, privacy: .public)") }
        (last, step, saving) = (nil, .choice, .not)
        filmNumber += 1
    }

    // MARK: The finished film

    /// The name of the original with the target ratio: "Hochzeit 9x16.mp4".
    var fileName: String {
        let ratio = project.project.targetRatio
        return "\((project.project.name as NSString).deletingPathExtension) \(ratio.width)x\(ratio.height).mp4"
    }

    /// Asks only for the right to add something, and only now.
    func saveToPhotos() {
        guard saving != .now else { return }
        saving = .now
        let (number, name) = (filmNumber, fileName)
        // The next export may take the place of this film, or the user deletes it, before Photos has it. A second name
        // for the same file keeps it until then, without another copy.
        let held = FileManager.default.temporaryDirectory.appending(path: "photos-" + UUID().uuidString + ".mp4")
        let holding = Result { try FileManager.default.linkItem(at: url, to: held) }
        Task {
            var result = Saving.failed
            do {
                try holding.get()
                #if DEBUG
                await TestHooks.holdSaving(of: held)
                #endif
                result = try await Self.addToPhotos(held, named: name) ? .done : .refused
            } catch {
                Logger.app.error("photos: \(error.logText, privacy: .public)")
            }
            try? FileManager.default.removeItem(at: held)
            if number == filmNumber { saving = result }
        }
    }

    private nonisolated static func addToPhotos(_ url: URL, named name: String) async throws -> Bool {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { return false }
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = name
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: options)
        }
        return true
    }
}

/// The film for other apps, under a name the user knows.
struct SharedFilm: Transferable {
    let url: URL
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .mpeg4Movie) { SentTransferredFile($0.url) }.suggestedFileName { $0.name }
    }
}
