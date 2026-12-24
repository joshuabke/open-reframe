// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import ReframeCore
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

    @Test func anInterruptionIsNoDamage() {
        let interrupted = error(AVFoundationErrorDomain, AVError.operationInterrupted.rawValue)
        #expect(SourceError.readFailed(frame: 7, underlying: interrupted).isInterruption)
        #expect(!SourceError.readFailed(frame: 7, underlying: error(AVFoundationErrorDomain, AVError.decodeFailed.rawValue)).isInterruption)
        #expect(!SourceError.readFailed(frame: 7, underlying: nil).isInterruption)
    }

    /// The description of the system names the file.
    @Test func theLogNeverGetsTheNameOfTheFile() throws {
        let file = URL(fileURLWithPath: "/nowhere/Hochzeit \"A/B\" 🎬.mov")
        let error = try #require(throws: (any Error).self) { try Data(contentsOf: file) }
        #expect(error.localizedDescription.contains("Hochzeit"))
        #expect(!error.logText.contains("Hochzeit"))
        #expect(error.logText.hasPrefix("NSCocoaErrorDomain 260"))
        #expect(!SourceError.readFailed(frame: 3, underlying: error).logText.contains("Hochzeit"))
    }
}
