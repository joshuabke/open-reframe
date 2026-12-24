// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

extension Error {
    /// A video in iCloud could not be fetched. Photos and Files wrap the reason in errors of their own.
    public var isConnectionMissing: Bool {
        hasCause {
            switch ($0.domain, $0.code) {
            case (NSURLErrorDomain, _): true
            // PHPhotosError: networkAccessRequired and networkError.
            case ("PHPhotosErrorDomain", 3164), ("PHPhotosErrorDomain", 3169): true
            // NSFileProviderError.serverUnreachable.
            case ("NSFileProviderErrorDomain", -1004): true
            case (NSCocoaErrorDomain, CocoaError.ubiquitousFileUnavailable.rawValue),
                 (NSCocoaErrorDomain, CocoaError.ubiquitousFileUbiquityServerNotAvailable.rawValue): true
            default: false
            }
        }
    }

    /// AVFoundation can do nothing with the file: broken, or a format it does not know.
    public var isUnreadableFile: Bool {
        if self is SourceError { return true }
        let codes = [AVError.fileFormatNotRecognized, .fileFailedToParse, .decoderNotFound].map(\.rawValue)
        return hasCause { $0.domain == AVFoundationErrorDomain && codes.contains($0.code) }
    }

    /// iOS took the decoder or the writer away, as it does in the background. The video is fine.
    public var isInterruption: Bool {
        if case .readFailed(_, let inner?)? = self as? SourceError { return inner.isInterruption }
        return hasCause {
            switch ($0.domain, $0.code) {
            // AVError.operationInterrupted and mediaServicesWereReset, which macOS does not have.
            case (AVFoundationErrorDomain, -11847), (AVFoundationErrorDomain, -11819): true
            // kVTInvalidSessionErr, kVTVideoDecoderNotAvailableNowErr and kVTVideoEncoderNotAvailableNowErr.
            case (NSOSStatusErrorDomain, -12903), (NSOSStatusErrorDomain, -12913), (NSOSStatusErrorDomain, -12915): true
            default: false
            }
        }
    }

    private func hasCause(_ passes: (NSError) -> Bool) -> Bool {
        let error = self as NSError
        return passes(error) || error.underlyingErrors.contains { $0.hasCause(passes) }
    }
}
