// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// Numbers, times and sizes as the app writes them.
enum Texts {
    /// "62 %". Only what is finished is 100.
    static func percent(_ fraction: Double) -> String {
        (min(max(fraction, 0), 1) * 100).rounded(.down).formatted(.number.precision(.fractionLength(0))) + "\u{a0}%"
    }

    /// "0:52", "14:05" or "1:02:40".
    static func clock(_ seconds: Double) -> String {
        let whole = Int(max(0, seconds))
        return Duration.seconds(whole).formatted(whole < 3600 ? .time(pattern: .minuteSecond) : .time(pattern: .hourMinuteSecond))
    }

    /// "6,3 s", from a minute on "1:12".
    static func length(_ seconds: Double) -> String {
        if seconds >= 59.95 { return clock(seconds.rounded()) }
        return seconds.formatted(.number.precision(.fractionLength(1))) + "\u{a0}s"
    }

    /// "42 Minuten", "2 Stunden, 10 Minuten".
    static func minutes(_ seconds: Double) -> String {
        Duration.seconds((seconds / 60).rounded() * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    /// "1,4×".
    static func zoom(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) + "×" }

    /// "1080 × 1920".
    static func pixels(_ width: Int, _ height: Int) -> String { "\(width)\u{a0}×\u{a0}\(height)" }

    /// "25", "29,97".
    static func rate(_ framesPerSecond: Double) -> String { framesPerSecond.formatted(.number.precision(.fractionLength(0 ... 2)).grouping(.never)) }

    /// "noch etwa 3 Minuten".
    static func rest(_ seconds: Double) -> String { seconds < 50 ? "noch unter 1 Minute" : "noch etwa \(minutes(seconds))" }

    static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

    /// "Heute um 14:10 Uhr", "20. Dezember", "20. Dezember 2025".
    static func day(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Heute um \(date.formatted(date: .omitted, time: .shortened)) Uhr" }
        let isThisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        let style = Date.FormatStyle().day().month(.wide)
        return date.formatted(isThisYear ? style : style.year())
    }
}
