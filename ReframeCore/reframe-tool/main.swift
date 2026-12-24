// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import ReframeCore

struct Info: Encodable {
    struct Time: Encodable {
        var rate: FrameRate
        var isConstant: Bool
        var frames: Int
        var zero: MediaTime
    }

    var source: SourceFacts
    var timeline: Time
}

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2, arguments.first == "info", let path = arguments.last else {
    fail("usage: reframe-tool info <video>", code: 64)
}
do {
    let source = try await Source(url: URL(fileURLWithPath: path))
    let timeline = source.timeline
    let info = Info(source: source.facts, timeline: .init(
        rate: timeline.rate, isConstant: timeline.isConstant, frames: timeline.length, zero: MediaTime(timeline.zero)
    ))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try encoder.encode(info), as: UTF8.self))
} catch {
    fail("cannot read the video: \(error)", code: 1)
}
