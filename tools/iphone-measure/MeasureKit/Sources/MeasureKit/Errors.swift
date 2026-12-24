// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import MeasureSupport

/// A failure with a sentence for the report and, where there is one, the system's error code.
public struct MeasureError: Error {
    public let text: String
    public let status: OSStatus?

    public init(_ text: String, status: OSStatus? = nil) {
        self.text = text
        self.status = status
    }
}

/// An error in the middle of a video, with the number of pictures that were fine.
struct StoppedError: Error {
    let frames: Int
    let underlying: any Error
}

/// The error with its codes, as it goes into the report.
public func describe(_ error: any Error) -> String {
    switch error {
    case let error as MeasureError:
        return error.status.map { "\(error.text) (Code \($0))" } ?? error.text
    case let error as StoppedError:
        return "nach \(error.frames) Bildern: \(describe(error.underlying))"
    default:
        let error = error as NSError
        var text = "\(error.domain) \(error.code): \(error.localizedDescription)"
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += " [\(underlying.domain) \(underlying.code)]"
        }
        return text
    }
}

func check(_ status: OSStatus, _ what: String) throws {
    if status != noErr { throw MeasureError(what, status: status) }
}

/// Runs AVFoundation set-up code that raises an exception instead of returning an error.
func catchingException<T>(_ body: () throws -> T) throws -> T {
    var result: Result<T, any Error>?
    if let exception = MeasureCatchException({ result = Result { try body() } }) { throw exception }
    return try result!.get()
}
