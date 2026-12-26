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

    /// The video itself is the reason: broken, or in a format this device cannot decode. To try again would not help.
    public var isUnreadableFile: Bool {
        if let error = self as? SourceError {
            guard case .readFailed(_, let inner) = error else { return true }
            return inner?.isUnreadableFile ?? false
        }
        return hasCause {
            switch ($0.domain, $0.code) {
            case (AVFoundationErrorDomain, AVError.fileFormatNotRecognized.rawValue), (AVFoundationErrorDomain, AVError.fileFailedToParse.rawValue),
                 (AVFoundationErrorDomain, AVError.decoderNotFound.rawValue), (NSCocoaErrorDomain, CocoaError.fileReadCorruptFile.rawValue): true
            // kVTCouldNotFindVideoDecoderErr and kVTVideoDecoderUnsupportedDataFormatErr.
            case (NSOSStatusErrorDomain, -12906), (NSOSStatusErrorDomain, -12910): true
            default: false
            }
        }
    }

    /// There is no room for the video, neither for iOS nor for the app.
    public var isPhoneFull: Bool {
        // PHPhotosError.notEnoughSpace.
        isOutOfSpace || hasCause { $0.domain == "PHPhotosErrorDomain" && $0.code == 3305 }
    }

    /// iOS took the decoder or the writer away, as it does in the background. The video is fine.
    public var isInterruption: Bool {
        if case .readFailed(_, let inner?)? = self as? SourceError { return inner.isInterruption }
        return hasCause {
            switch ($0.domain, $0.code) {
            // AVError.operationInterrupted and mediaServicesWereReset, which macOS does not have.
            case (AVFoundationErrorDomain, -11847), (AVFoundationErrorDomain, -11819): true
            case (AVFoundationErrorDomain, AVError.decoderTemporarilyUnavailable.rawValue), (AVFoundationErrorDomain, AVError.encoderTemporarilyUnavailable.rawValue): true
            // kVTInvalidSessionErr, kVTVideoDecoderNotAvailableNowErr and kVTVideoEncoderNotAvailableNowErr.
            case (NSOSStatusErrorDomain, -12903), (NSOSStatusErrorDomain, -12913), (NSOSStatusErrorDomain, -12915): true
            default: false
            }
        }
    }

    /// A decoder did not come back, and neither did a new one at the same place. That says nothing about the video.
    public var isHang: Bool {
        if case .readFailed(_, let inner?)? = self as? SourceError { return inner.isHang }
        return self is ReaderHangs
    }

    private func hasCause(_ passes: (NSError) -> Bool) -> Bool {
        let error = self as NSError
        return passes(error) || error.underlyingErrors.contains { $0.hasCause(passes) }
    }
}
