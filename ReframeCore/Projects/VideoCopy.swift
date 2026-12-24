// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation

/// The app's own copy of a picked video.
enum VideoCopy {
    /// A clone if the volume allows it: it is there at once and takes no space. Otherwise a real copy, if there is room.
    /// - Parameter reserve: bytes that have to be free afterwards.
    static func make(of video: URL, at target: URL, reserve: Int64, progress: (Double) -> Void) async throws {
        try Task.checkCancellation()
        let isCloned = video.withUnsafeFileSystemRepresentation { from in
            target.withUnsafeFileSystemRepresentation { to in clonefile(from!, to!, 0) == 0 }
        }
        let input = try FileHandle(forReadingFrom: video)
        defer { try? input.close() }
        let size = Int64(try input.seekToEnd())
        try input.seek(toOffset: 0)
        // iOS makes room by deleting what can be loaded again, so that counts as free.
        let needed = reserve + (isCloned ? 0 : size)
        guard let free = freeBytes(at: target.deletingLastPathComponent()), free >= needed else {
            throw LibraryError.diskFull(needed: needed)
        }
        if isCloned { return progress(1) }

        try Data().write(to: target, options: .withoutOverwriting)
        let output = try FileHandle(forWritingTo: target)
        defer { try? output.close() }
        var done: Int64 = 0
        while try autoreleasepool(invoking: {
            guard let part = try input.read(upToCount: 4 << 20), !part.isEmpty else { return false }
            try output.write(contentsOf: part)
            done += Int64(part.count)
            return true
        }) {
            progress(min(1, Double(done) / Double(size)))
            await Task.yield()
            try Task.checkCancellation()
        }
        try output.synchronize()
    }

    private static func freeBytes(at folder: URL) -> Int64? {
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        // The first one is 0 on volumes that know nothing to delete.
        return [values?.volumeAvailableCapacityForImportantUsage, values?.volumeAvailableCapacity.map(Int64.init)].compactMap(\.self).max()
    }
}

extension Error {
    /// Foundation and AVFoundation wrap the error of the file system.
    var isOutOfSpace: Bool {
        let error = self as NSError
        switch (error.domain, error.code) {
        case (NSCocoaErrorDomain, CocoaError.fileWriteOutOfSpace.rawValue), (NSPOSIXErrorDomain, Int(ENOSPC)),
             (NSPOSIXErrorDomain, Int(EDQUOT)), (AVFoundationErrorDomain, AVError.diskFull.rawValue), (NSOSStatusErrorDomain, -34): return true
        default: return error.underlyingErrors.contains { $0.isOutOfSpace }
        }
    }
}
