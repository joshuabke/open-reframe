// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
@testable import ReframeCore
import Testing

struct ErrorCausesTests {
    func error(_ domain: String, _ code: Int, _ inner: (any Error)? = nil) -> NSError {
        NSError(domain: domain, code: code, userInfo: inner.map { [NSUnderlyingErrorKey: $0] } ?? [:])
    }

    @Test func findsAMissingConnectionInsideOtherErrors() {
        #expect(error("NSItemProviderErrorDomain", -1000, error("PHPhotosErrorDomain", 3169)).isConnectionMissing)
        #expect(error(NSCocoaErrorDomain, 256, error(NSURLErrorDomain, NSURLErrorNotConnectedToInternet)).isConnectionMissing)
        #expect(!error(NSCocoaErrorDomain, CocoaError.fileReadCorruptFile.rawValue).isConnectionMissing)
    }

    /// As the system reports it for such a file, not as it may be in the documentation.
    @Test(arguments: ["mov", "mp4"]) func aFileThatIsNoVideoIsUnreadable(ending: String) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Kamera_B_raw." + ending)
        try Data("no video".utf8).write(to: file)
        let error = try await #require(throws: (any Error).self) { try await Source(url: file) }
        #expect(error.isUnreadableFile, "\(error.logText)")
        #expect(!URLError(.notConnectedToInternet).isUnreadableFile)
    }

    @Test func findsAFullPhoneInsideOtherErrors() {
        #expect(error("NSItemProviderErrorDomain", -1000, error(NSCocoaErrorDomain, CocoaError.fileWriteOutOfSpace.rawValue)).isPhoneFull)
        #expect(error(NSCocoaErrorDomain, 512, error(NSPOSIXErrorDomain, Int(ENOSPC))).isPhoneFull)
        #expect(error("NSItemProviderErrorDomain", -1000, error("PHPhotosErrorDomain", 3305)).isPhoneFull)
        #expect(!error("PHPhotosErrorDomain", 3169).isPhoneFull)
    }

    @Test func anInterruptionIsNoDamage() {
        let interrupted = error(AVFoundationErrorDomain, -11847)
        #expect(SourceError.readFailed(frame: 7, underlying: interrupted).isInterruption)
        #expect(!SourceError.readFailed(frame: 7, underlying: error(AVFoundationErrorDomain, AVError.decodeFailed.rawValue)).isInterruption)
        #expect(!SourceError.readFailed(frame: 7, underlying: nil).isInterruption)
    }

    /// As the pass reports it, see `ReaderHangsTests`.
    @Test func aDecoderThatHangsIsNoDamage() {
        let hang = SourceError.readFailed(frame: 7, underlying: ReaderHangs())
        #expect(hang.isHang && !hang.isInterruption && !hang.isUnreadableFile)
        for other in [nil, error(AVFoundationErrorDomain, AVError.decodeFailed.rawValue), error(AVFoundationErrorDomain, -11847)] {
            #expect(!SourceError.readFailed(frame: 7, underlying: other).isHang)
        }
    }

    /// The description of the system names the file.
    @Test func theLogNeverGetsTheNameOfTheFile() throws {
        let file = URL(fileURLWithPath: "/nowhere/Hochzeit \"A:B\" 🎬.mov")
        let error = try #require(throws: (any Error).self) { try Data(contentsOf: file) }
        #expect(error.localizedDescription.contains("Hochzeit"))
        #expect(!error.logText.contains("Hochzeit"))
        #expect(error.logText.hasPrefix("NSCocoaErrorDomain 260"))
        #expect(!SourceError.readFailed(frame: 3, underlying: error).logText.contains("Hochzeit"))
    }
}
