// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// An `AVAssetReader` did not come back. That happens now and then on a busy device, also with a good file: it waits for
/// the decoder and never gets an answer. To read the same place again with a new one helps.
struct ReaderHangs: Error {
    /// How long somebody waits for one picture or piece of sound. A slow device needs a second at most, so this is far
    /// from what a hot iPhone does with large ProRes, and still short enough that nobody gives up on the app.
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
