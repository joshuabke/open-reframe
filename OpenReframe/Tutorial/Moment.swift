// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// A moment in the round of a card. Everything that moves in a drawing is worked out from it, so any of them can be drawn
/// alone, and nothing runs on by itself.
struct Moment {
    /// Seconds since the round began.
    let time: Double
    /// Nothing moves. What the fingers do is then shown by a sign.
    var isStill = false

    /// Like `@keyframes` in the mockups: what the value is at some times, in seconds. Before the first and after the last it stays.
    func value(_ stops: KeyValuePairs<Double, Double>, _ curve: UnitCurve = .linear) -> Double {
        var last = stops[0]
        guard time > last.key else { return last.value }
        for stop in stops.dropFirst() {
            if time < stop.key { return last.value + (stop.value - last.value) * curve.value(at: (time - last.key) / (stop.key - last.key)) }
            last = stop
        }
        return last.value
    }
}

extension UnitCurve {
    /// How fingers go, and what they move.
    static let finger = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.4, y: 0), endControlPoint: UnitPoint(x: 0.2, y: 1))
}

/// Goes through the moments of a card, round after round, as long as it runs. It begins anew whenever it is started, and stopped it
/// stays as it was: it may still be seen while it leaves the screen.
struct Rounds<Drawing: View>: View {
    let duration: Double
    let runs: Bool
    @ViewBuilder let drawing: (Moment) -> Drawing
    @State private var start: Date?
    @State private var stopped = Moment(time: 0)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: start == nil)) { context in
            drawing(start.map { moment(at: context.date, since: $0) } ?? stopped)
        }
        .onChange(of: runs, initial: true) {
            if runs {
                start = .now
            } else if let start {
                (stopped, self.start) = (moment(at: .now, since: start), nil)
            }
        }
    }

    private func moment(at date: Date, since start: Date) -> Moment {
        Moment(time: max(0, date.timeIntervalSince(start)).truncatingRemainder(dividingBy: duration))
    }
}
