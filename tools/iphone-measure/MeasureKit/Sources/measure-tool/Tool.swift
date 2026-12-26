// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import MeasureKit

/// Runs the measurements on a Mac, to check them, and makes the test videos for the iPhone.
@main
struct Tool {
    static func main() async {
        var arguments = Array(CommandLine.arguments.dropFirst())
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
            defer { arguments.removeSubrange(index...index + 1) }
            return arguments[index + 1]
        }
        let frames = value("--frames").flatMap(Int.init), longFrames = value("--long-frames").flatMap(Int.init)
        let copied = value("--copied")
        let seconds = value("--seconds").flatMap(Double.init)
        let spec = value("--spec"), pairs = value("--pairs").flatMap(Int.init)
        guard arguments.count == 2, frames ?? 1 > 0, longFrames ?? 1 > 0, pairs ?? 1 > 0 else {
            print("""
            measure-tool videos <folder> [--frames n]
            measure-tool run <folder> [--frames n] [--long-frames n] [--copied <folder>]
            measure-tool away <folder> [--seconds n]
            measure-tool search <folder> [--frames n] [--copied <folder>] [--pairs n] [--spec \(ClipSpec.search.id)]
            """)
            exit(64)
        }
        let folder = URL(filePath: arguments[1])
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            switch arguments[0] {
            case "videos":
                try await makeVideosForIPhone(in: folder, frames: frames ?? 300) { print($0) }
            case "run", "search":
                var options = MeasureOptions(
                    workDirectory: folder.appending(path: "work"), copiedVideos: copied.map { URL(filePath: $0) })
                if let frames { (options.frames, options.searchFrames) = (frames, frames) }
                if let pairs { options.searchPairs = pairs }
                if let longFrames { options.longFrames = longFrames }
                let store = ReportStore(directory: folder)
                store.startOver()
                let device = MeasureStep(id: "device", title: "Gerät") { $0.replaceLines(deviceLines()) }
                let search = ClipSpec.search
                let kinds = [
                    search, ClipSpec(search.width, search.height, .hevc, bits: 10, .c422, megabits: 200),
                    ClipSpec(search.width, search.height, .proRes422HQ, bits: 10, .c422, megabits: 2100),
                ]
                let steps = arguments[0] == "run" ? foregroundSteps(options)
                    : searchSteps(options, spec: kinds.first { $0.id == spec } ?? search)
                await runSteps([device] + steps, store: store, phase: AppPhase()) { _ in }
                print(store.report?.text ?? "")
            case "away":
                var options = MeasureOptions(workDirectory: folder.appending(path: "work"))
                if let seconds { (options.awaySeconds, options.awayBudget) = (seconds, .infinity) }
                let store = ReportStore(directory: folder), phase = AppPhase()
                store.startOver()
                // A Mac takes nothing away, so here it only shows whether everything works, how fast, and how far from Metal.
                let away = Away(options, store: store, phase: phase, app: Away.App(
                    requestTime: { Grant(time: EndlessTime(), lines: ["Mac: ohne Aufgabe"]) }, waitForTap: {},
                    call: { if $0 != nil { phase.left() } }))
                let device = MeasureStep(id: "device", title: "Gerät") { $0.replaceLines(deviceLines()) }
                await runSteps([device] + away.steps, store: store, phase: phase) { _ in }
                await away.finish(stay: 0)
                print(store.report?.text ?? "")
            default:
                print("Unbekannt: \(arguments[0])")
                exit(64)
            }
        } catch {
            print(describe(error))
            exit(1)
        }
    }
}

private struct EndlessTime: BackgroundTime {
    let isExpired = false
    func report(_ done: Double, of total: Double) {}
    func say(_ title: String, _ subtitle: String) {}
    func finish() async {}
}
