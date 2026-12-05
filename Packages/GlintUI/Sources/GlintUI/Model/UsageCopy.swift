//  UsageCopy.swift — the usage meter as one line per engine (PLAN §7 M4:
//  "usage meter visible"; DESIGN §9.5).
//
//  Since M6a the meter is a line on the engine card's ready panel, in
//  Settings › AI and Choose your AI — "ChatGPT · 42 % of the 5-hour limit ·
//  resets 14:30", uppercase by rendering over a `UsageBar` (D39) — and no
//  longer a row under the menu bar's `Engine ▸` (D21). App has no test
//  target, so the phrasing is a value here and the App only shows it
//  (CLAUDE.md, "a correct, tested helper that no caller calls").
//
//  Four rules, each tested in `UsageCopyTests`:
//
//  * **The provider's word beats the numbers.** `UsageSnapshot.isAtLimit` —
//    `usageAllowed == false` or a named limit — reads "Usage limit reached"
//    whatever the percentages say, and with no reset time: the Codex schema
//    tells clients not to infer recovery from percentages or reset times.
//  * **Windows are named from their length, never from the provider.** 300
//    minutes is "5-hour" and 10 080 is "weekly" for whichever engine reports
//    them; that these are Codex's and Claude's windows is not something this
//    file knows.
//  * **No figure that was not reported.** No windows, no percentage.
//  * **A figure that is not fresh says when it is from** — "as of 14:02" — so
//    a meter read before the engine was torn down for the night is not taken
//    for this morning's.

import Foundation
import GlintCore

public enum UsageCopy {
    /// How long a snapshot counts as current. Older ones carry their time.
    /// The meter is refreshed at the end of every turn, on activation and by
    /// the engine's own pushes (no timer: idle CPU is an acceptance item,
    /// PLAN M6b), so a minute-old figure is already a figure from earlier.
    public static let freshFor: TimeInterval = 60

    /// One engine's meter, in one line. `now`, `locale` and `timeZone` are
    /// the caller's so the line is a pure function of them.
    public static func line(
        _ snapshot: UsageSnapshot?,
        engine: EngineID,
        now: Date,
        locale: Locale = .current,
        timeZone: TimeZone = .current
    ) -> String {
        let times = TimeWriter(now: now, locale: locale, timeZone: timeZone)
        var parts = [Copy.label(engine)]
        guard let snapshot else {
            parts.append(noneYet)
            return parts.joined(separator: Copy.separator)
        }
        if snapshot.isAtLimit {
            parts.append(limitReached)
        } else if let window = mostUsedWindow(snapshot) {
            parts.append(share(percent(window.usedFraction), of: windowName(minutes: window.windowMinutes)))
            if let reset = window.resetsAt, reset > now {
                parts.append(resets(times.time(of: reset)))
            }
        } else {
            parts.append(snapshot.usageAllowed == true ? available : notReported)
        }
        if now.timeIntervalSince(snapshot.observedAt) > freshFor {
            parts.append(asOf(times.time(of: snapshot.observedAt)))
        }
        return parts.joined(separator: Copy.separator)
    }

    /// How much of the bar under the line is filled (`UsageBar`, Settings ›
    /// AI): the share the line names, so the picture never says more than
    /// the words. A limit the provider says is reached is a full bar, whatever
    /// the percentages say; the window closest to its limit fills it
    /// otherwise; and with no figure there is no bar (`nil`).
    public static func fraction(_ snapshot: UsageSnapshot?) -> Double? {
        guard let snapshot else { return nil }
        if snapshot.isAtLimit { return 1 }
        guard let window = mostUsedWindow(snapshot) else { return nil }
        return Double(percent(window.usedFraction)) / 100
    }

    // MARK: - Its words (DESIGN §9.5)

    static let noneYet = "No usage reported yet"
    static let limitReached = "Usage limit reached"
    static let available = "Usage available"
    static let notReported = "Usage not reported"

    /// `42 % of the 5-hour limit`; `of the usage limit` for a window with no
    /// length.
    static func share(_ percent: Int, of window: String?) -> String {
        "\(percent) % of the \(window ?? "usage") limit"
    }

    static func resets(_ time: String) -> String { "resets \(time)" }

    static func asOf(_ time: String) -> String { "as of \(time)" }

    // MARK: - Pieces

    /// The window closest to its limit — the one that will stop the engine
    /// first. A tie goes to the primary. A window whose fraction is not a
    /// number is not a figure, and is skipped.
    static func mostUsedWindow(_ snapshot: UsageSnapshot) -> UsageSnapshot.Window? {
        [snapshot.primary, snapshot.secondary]
            .compactMap { $0 }
            .filter(\.usedFraction.isFinite)
            .reduce(nil) { best, window in
                guard let best else { return window }
                return window.usedFraction > best.usedFraction ? window : best
            }
    }

    /// Whole percent, nearest, within 0…100 — but never `100` for a window
    /// that is not full: "100 %" next to an engine that still answers reads
    /// as a contradiction. Total over every `Double`: `line` never passes a
    /// NaN (`mostUsedWindow` skips one), but converting one to `Int` traps,
    /// and a provider's odd number must not be able to end the app.
    static func percent(_ fraction: Double) -> Int {
        guard !fraction.isNaN else { return 0 }
        let rounded = Int((min(max(fraction, 0), 1) * 100).rounded())
        return fraction < 1 ? min(rounded, 99) : 100
    }

    /// A window's adjective from its length alone: `weekly` for seven days,
    /// `N-day` for whole days from two, `N-hour` for whole hours (so a day is
    /// `24-hour`), `N-minute` otherwise; `nil` for no length or a nonsense
    /// one.
    static func windowName(minutes: Int?) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        let day = 24 * 60
        if minutes == 7 * day { return "weekly" }
        if minutes % day == 0, minutes >= 2 * day { return "\(minutes / day)-day" }
        if minutes % 60 == 0 { return "\(minutes / 60)-hour" }
        return "\(minutes)-minute"
    }

    /// Times as the user's clock writes them: the time alone today, the
    /// weekday and time within a week either way, the date beyond.
    struct TimeWriter {
        let now: Date
        let locale: Locale
        let timeZone: TimeZone

        func time(of date: Date) -> String {
            var calendar = locale.calendar
            calendar.timeZone = timeZone
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.calendar = calendar
            let days = calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)
            ).day ?? 0
            switch abs(days) {
            case 0: formatter.setLocalizedDateFormatFromTemplate("jmm")
            case 1 ... 6: formatter.setLocalizedDateFormatFromTemplate("EEE jmm")
            default: formatter.setLocalizedDateFormatFromTemplate("d MMM")
            }
            return formatter.string(from: date)
        }
    }
}
