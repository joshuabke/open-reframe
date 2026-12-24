// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

extension Error {
    /// What the log may say about an error: domains and codes, one inside the other. The description of the system often
    /// holds the name of the file, and that belongs to the user.
    public var logText: String {
        if let error = self as? SourceError {
            switch error {
            case .noPictures: return "no pictures"
            case .notDecodable: return "not decodable"
            case .unknownFormat(let codec): return "unknown format \(codec)"
            case .changedSpeed: return "changed speed"
            case .readFailed(let frame, let inner): return "read failed at frame \(frame)" + (inner.map { " < " + $0.logText } ?? "")
            }
        }
        if case .failed(let inner)? = self as? LibraryError { return "library < " + inner.logText }
        let error = self as NSError
        return (["\(error.domain) \(error.code)"] + error.underlyingErrors.map(\.logText)).joined(separator: " < ")
    }
}
