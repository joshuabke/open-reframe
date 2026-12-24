// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// A disk of its own. Nothing can be cloned onto it, and it is soon full.
func withSmallDisk(megabytes: Int, _ body: (URL) async throws -> Void) async throws {
    try await withTemporaryFolder { folder in
        let (image, disk) = (folder.appendingPathComponent("disk.dmg"), folder.appendingPathComponent("disk"))
        let hdiutil = { (arguments: [String]) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            process.arguments = arguments + ["-quiet"]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw TestVideo.Failure(description: "hdiutil \(arguments[0]): \(process.terminationStatus)") }
        }
        try hdiutil(["create", "-size", "\(megabytes)m", "-fs", "HFS+", "-volname", "small", image.path])
        try hdiutil(["attach", image.path, "-nobrowse", "-mountpoint", disk.path])
        do {
            try await body(disk)
        } catch {
            try? hdiutil(["detach", disk.path, "-force"])
            throw error
        }
        try hdiutil(["detach", disk.path, "-force"])
    }
}
