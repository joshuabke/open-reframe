// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// An `AVAssetReader` did not come back. With a good file too it now and then waits for ever, seen when it read across two
/// parts of an edit list. To read the same place again with a new one helps.
struct ReaderHangs: Error {
    /// How long somebody waits for one picture or piece of sound. The slowest one measured on
    /// an iPhone, HEVC with 7680x4320 and 4:2:2, takes 28 ms. That leaves a lot of room for a hot one.
    @TaskLocal static var limit = 20
}

extension DispatchQueue {
    /// Runs a call that blocks a thread, and waits for it so many seconds, or until the task is cancelled. Then the call
    /// goes on by itself and keeps what it uses: `cancelReading` from outside while a reader waits crashes the process.
    ///
    /// The seconds are counted one by one. While iOS suspends the app no more than one passes, whatever the clock says.
    func call<Value: Sendable>(limit: Int, _ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        let (values, end) = AsyncThrowingStream.makeStream(of: Value.self)
        async {
            do {
                end.yield(try work())
                end.finish()
            } catch { end.finish(throwing: error) }
        }
        let watch = Task {
            for _ in 0 ..< limit { try await Task.sleep(for: .seconds(1)) }
            end.finish(throwing: ReaderHangs())
        }
        defer { watch.cancel() }
        for try await value in values { return value }
        throw CancellationError()
    }
}
