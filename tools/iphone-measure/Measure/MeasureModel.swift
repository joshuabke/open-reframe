// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import MeasureKit
import Observation
import UIKit

@MainActor @Observable
final class MeasureModel {
    enum Stage { case preparing, ready, running }

    private(set) var stage = Stage.preparing
    private(set) var status = "Ein Testvideo wird vorbereitet"
    private(set) var report: Report?
    var includesLongRun: Bool

    private let phase = AppPhase()
    @ObservationIgnored private var store: ReportStore!
    @ObservationIgnored private var load: Result<BackgroundLoad, any Error>?
    private var options: MeasureOptions
    /// Apart from the other test videos, which survive a restart of the app.
    private let backgroundDirectory: URL

    /// From the launch arguments: `-run all` measures without a tap, `-run search` only the search for Cuts, `-run rest`
    /// goes on after the app was ended, `-long NO` leaves out the long run, `-frames` and `-longframes` shorten everything for a try in the simulator.
    private let launchRun: String?

    init() {
        let arguments = UserDefaults.standard, documents = URL.documentsDirectory, caches = URL.cachesDirectory
        includesLongRun = arguments.object(forKey: "long") == nil || arguments.bool(forKey: "long")
        launchRun = arguments.string(forKey: "run")
        backgroundDirectory = caches.appending(path: "Background")
        options = MeasureOptions(
            workDirectory: caches.appending(path: "Clips"), copiedVideos: documents)
        if arguments.integer(forKey: "frames") > 0 {
            (options.frames, options.searchFrames) = (arguments.integer(forKey: "frames"), arguments.integer(forKey: "frames"))
        }
        if arguments.integer(forKey: "longframes") > 0 { options.longFrames = arguments.integer(forKey: "longframes") }

        store = ReportStore(directory: documents) { [weak self] _ in
            // Read again on the main actor: these hops may overtake each other.
            Task { @MainActor in self?.report = self?.store.report }
        }
        report = store.report

        let center = NotificationCenter.default, phase = phase
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { _ in
            phase.left()
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { _ in
            phase.returned()
        }
    }

    var canContinue: Bool { stage != .running && report.map { $0.finished == nil && !$0.steps.isEmpty } ?? false }

    func prepare() async {
        guard stage == .preparing, load == nil else { return }
        // At once, so that whoever fetches the report never takes the last one for the new one.
        if ["all", "search"].contains(launchRun) { store.startOver() }
        await prepareBackgroundLoad()
        stage = .ready
        status = "Bereit"
        switch launchRun {
        case "all": start(over: true)
        case "search": startSearch(over: true)
        case "rest": goOn()
        default: break
        }
    }

    /// Goes on with whatever was begun.
    func goOn() {
        if store.report?.isSearch == true { startSearch(over: false) } else { start(over: false) }
    }

    /// Only the search for Cuts, which nobody has to leave the app for.
    func startSearch(over: Bool) {
        guard stage == .ready else { return }
        stage = .running
        status = "In der App bleiben, bis hier „Fertig“ steht"
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            if over { store.startOver() }
            await runSteps([deviceStep] + searchSteps(options), store: store, phase: phase) { text in
                Task { @MainActor in self.show(text) }
            }
            try? FileManager.default.removeItem(at: options.workDirectory)
            UIApplication.shared.isIdleTimerDisabled = false
            stage = .ready
            status = "Fertig"
        }
    }

    func start(over: Bool) {
        guard stage == .ready, let load else { return }
        stage = .running
        status = "Noch in der App bleiben, es geht gleich los"
        // First of all: the user may leave at any moment, and then it is too late to ask.
        var request: Task<Grant<any BackgroundTime>, Never>?
        if case .success = load, over || store.needs(backgroundStepID) {
            request = Task { await requestBackgroundTime(phase: phase) }
        }
        UIApplication.shared.isIdleTimerDisabled = true
        options.includesLongRun = includesLongRun
        Task {
            if over {
                try? FileManager.default.removeItem(at: options.workDirectory)
                store.startOver()
            }
            let steps = [deviceStep, backgroundStep(load, request: request)] + foregroundSteps(options)
            await runSteps(steps, store: store, phase: phase) { text in
                Task { @MainActor in self.show(text) }
            }
            try? FileManager.default.removeItem(at: options.workDirectory)
            UIApplication.shared.isIdleTimerDisabled = false
            // The test in the background used up its video.
            stage = .preparing
            await prepareBackgroundLoad()
            stage = .ready
            status = "Fertig"
        }
    }

    private func show(_ text: String) {
        if stage == .running { status = text }
    }

    private func prepareBackgroundLoad() async {
        try? FileManager.default.removeItem(at: backgroundDirectory)
        do { load = .success(try await BackgroundLoad(
                workDirectory: backgroundDirectory, phase: phase, frames: options.frames)) } catch {
            load = .failure(error)
        }
    }

    private var deviceStep: MeasureStep {
        MeasureStep(id: "device", title: "Gerät", needsForeground: false) { context in
            let battery = await MainActor.run {
                let device = UIDevice.current
                device.isBatteryMonitoringEnabled = true
                let charging = device.batteryState == .charging || device.batteryState == .full
                return "Akku \(Int(device.batteryLevel * 100)) %, \(charging ? "am Ladekabel" : "ohne Ladekabel")"
            }
            context.replaceLines(deviceLines() + [battery])
        }
    }
}
