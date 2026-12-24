// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Testing
@testable import MeasureKit

private struct Folder: ~Copyable {
    let url = FileManager.default.temporaryDirectory.appending(path: "measure-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
    var text: String { get throws { try String(contentsOf: url.appending(path: ReportStore.textFile), encoding: .utf8) } }
}

@Suite struct ReportTests {
    @Test func aFailureIsWrittenDownWithItsCodeAndTheRestGoesOn() async throws {
        let folder = try Folder()
        let store = ReportStore(directory: folder.url)
        await runSteps([
            MeasureStep(id: "a", title: "Erste") { _ in throw MeasureError("Kein Encoder", status: -12902) },
            MeasureStep(id: "b", title: "Zweite") {
                await $0.attempt("Teil eins") { throw NSError(domain: "AVFoundationErrorDomain", code: -11821) }
                await $0.attempt("Teil zwei") { "geht" }
            },
            MeasureStep(id: "c", title: "Dritte") { $0.log("fertig gemessen") },
        ], store: store, phase: AppPhase()) { _ in }
        let text = try folder.text
        #expect(text.contains("[FEHLER] Erste\n  Fehler: Kein Encoder (Code -12902)"))
        #expect(text.contains("[FEHLER] Zweite\n  Teil zwei: geht\n  Fehler: Teil eins: AVFoundationErrorDomain -11821"))
        #expect(text.contains("[OK] Dritte\n  fertig gemessen"))
        #expect(text.contains("Status: fertig"))
    }

    @Test func aStepThatKilledTheAppIsMarkedAndNotRunAgain() async throws {
        let folder = try Folder()
        let first = ReportStore(directory: folder.url)
        let ran = Counter()
        let steps = ["a", "b", "c"].map { id in MeasureStep(id: id, title: id) { _ in ran.add(id) } }
        first.plan(steps)
        first.change("a") { $0.state = .done }
        first.change("b") { $0.state = .running; $0.lines = ["Bild 40"] }

        let second = ReportStore(directory: folder.url)
        #expect(second.needs("c") && second.needs("neu") && !second.needs("a") && !second.needs("b"))
        #expect(try folder.text.contains("Status: nicht fertig, 2 von 3"))
        await runSteps(steps, store: second, phase: AppPhase()) { _ in }
        #expect(ran.all == ["c"])
        #expect(try folder.text.contains("[ABGEBROCHEN] b\n  Bild 40\n  Fehler: Die App wurde hier beendet"))
    }

    @Test func leavingTheAppSpoilsAStepThatNeedsTheScreen() async throws {
        let folder = try Folder()
        let store = ReportStore(directory: folder.url), phase = AppPhase()
        await runSteps([
            MeasureStep(id: "a", title: "Vorn") { _ in phase.left(); phase.returned() },
            MeasureStep(id: "b", title: "Hinten", needsForeground: false) { _ in phase.left(); phase.returned() },
        ], store: store, phase: phase) { _ in }
        #expect(store.report?.steps.map(\.state) == [.failed, .done])
    }

    @Test func nothingDelaysTheStepsTheUserWaitsForToLeaveTheApp() async throws {
        let folder = try Folder()
        let store = ReportStore(directory: folder.url), tapped = Stopwatch(), waited = Counter()
        await runSteps([
            MeasureStep(id: "a", title: "Gerät", needsForeground: false) { _ in },
            MeasureStep(id: "b", title: "Hinten", needsForeground: false) { _ in
                waited.add(tapped.seconds < 0.5 ? "gleich" : "zu spät")
            },
        ], store: store, phase: AppPhase()) { _ in }
        #expect(waited.all == ["gleich"])
    }

    @Test @MainActor func timeInTheBackgroundIsOnlyAskedForWhileTheAppIsOnScreen() async {
        let phase = AppPhase(), asked = Counter()
        let refusedOnLeaving = Offer<Int>("mit GPU") { asked.add("mit"); phase.left(); throw MeasureError("nein") }
        let granted = Offer("ohne GPU") { asked.add("ohne"); return 7 }

        let left = await firstGrant(of: [refusedOnLeaving, granted], phase: phase)
        #expect(asked.all == ["mit"])
        #expect(left.time == nil && left.leftTooEarly)
        #expect(await firstGrant(of: [granted], phase: phase).leftTooEarly)
        #expect(asked.all == ["mit"])

        phase.returned()
        let grant = await firstGrant(of: [Offer("mit GPU") { throw MeasureError("nein") }, granted], phase: phase)
        #expect(grant.time == 7 && !grant.leftTooEarly)
        #expect(grant.failures == ["mit GPU: nein"])
        #expect(grant.lines == ["ohne GPU: läuft"])
    }

    @Test func exceptionsOfAVFoundationBecomeErrors() {
        #expect(throws: (any Error).self) {
            try catchingException { NSArray().object(at: 3) }
        }
    }

    @Test func depthAndChromaComeFromTheHEVCHeader() {
        var header = [UInt8](repeating: 0, count: 23)
        header[16] = 0xFC | 2
        header[17] = 0xF8 | 2
        let (bits, chroma) = ClipFacts.readHVCC(Data(header))
        #expect(bits == 10)
        #expect(chroma == .c422)
        #expect(ClipFacts.readHVCC(Data([1, 2])) == (nil, nil))
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ item: String) { lock.withLock { items.append(item) } }
    var all: [String] { lock.withLock { items } }
}
