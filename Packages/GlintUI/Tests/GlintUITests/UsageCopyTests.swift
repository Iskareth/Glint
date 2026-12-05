//  UsageCopyTests.swift — the usage meter's line (PLAN §7 M4; DESIGN §9.5):
//  the provider's word over the numbers, windows named by length, no figure
//  that was not reported, and the age of one that is not fresh.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// A 24-hour clock in a fixed zone, so the strings are the same on every Mac.
private let britain = Locale(identifier: "en_GB")
private let utc = TimeZone(identifier: "UTC")!

/// Monday 5 October 2026, 14:05 UTC.
private let now = date(day: 5, hour: 14, minute: 5)

private func date(month: Int = 10, day: Int, hour: Int, minute: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    return calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

private func window(_ used: Double, minutes: Int? = 300, resets: Date? = nil) -> UsageSnapshot.Window {
    .init(usedFraction: used, windowMinutes: minutes, resetsAt: resets)
}

private func snapshot(
    primary: UsageSnapshot.Window? = nil,
    secondary: UsageSnapshot.Window? = nil,
    allowed: Bool? = true,
    reached: Bool = false,
    observed: Date = now
) -> UsageSnapshot {
    UsageSnapshot(primary: primary, secondary: secondary, usageAllowed: allowed, limitReached: reached,
                  observedAt: observed)
}

private func line(_ snapshot: UsageSnapshot?, engine: EngineID = .chatgpt, locale: Locale = britain) -> String {
    UsageCopy.line(snapshot, engine: engine, now: now, locale: locale, timeZone: utc)
}

// MARK: - The line

@Test func theMeterReadsAsTheExampleDoes() {
    let usage = snapshot(primary: window(0.42, minutes: 300, resets: date(day: 5, hour: 14, minute: 30)))
    #expect(line(usage) == "ChatGPT · 42 % of the 5-hour limit · resets 14:30")
}

/// "Clients must not infer recovery from percentages or reset times" (Codex
/// schema, `ordinaryUsageAllowed`): at the limit the line says so, with no
/// percentage and no reset time, whatever the windows say.
@Test func atTheLimitTheLineSaysSoWhateverTheNumbers() {
    let low = window(0.1, resets: date(day: 5, hour: 15, minute: 0))
    #expect(line(snapshot(primary: low, allowed: false)) == "ChatGPT · Usage limit reached")
    #expect(line(snapshot(primary: low, allowed: true, reached: true)) == "ChatGPT · Usage limit reached")
    #expect(line(snapshot(allowed: nil, reached: true)) == "ChatGPT · Usage limit reached")
}

/// Never per provider: the same snapshot reads the same for either engine,
/// but for the name in front.
@Test func theLineIsTheSameForEitherEngineButForItsName() {
    let usage = snapshot(primary: window(0.42, resets: date(day: 5, hour: 14, minute: 30)))
    #expect(line(usage, engine: .claude) == "Claude · 42 % of the 5-hour limit · resets 14:30")
    #expect(line(usage, engine: .claude).dropFirst("Claude".count) == line(usage).dropFirst("ChatGPT".count))
}

// MARK: - Which window, and its name

@Test func windowsAreNamedFromTheirLengthAlone() {
    #expect(UsageCopy.windowName(minutes: 300) == "5-hour")
    #expect(UsageCopy.windowName(minutes: 10080) == "weekly")
    #expect(UsageCopy.windowName(minutes: 60) == "1-hour")
    #expect(UsageCopy.windowName(minutes: 1440) == "24-hour")
    #expect(UsageCopy.windowName(minutes: 2880) == "2-day")
    #expect(UsageCopy.windowName(minutes: 43200) == "30-day")
    #expect(UsageCopy.windowName(minutes: 20160) == "14-day")
    #expect(UsageCopy.windowName(minutes: 90) == "90-minute")
    #expect(UsageCopy.windowName(minutes: nil) == nil)
    #expect(UsageCopy.windowName(minutes: 0) == nil)
    #expect(UsageCopy.windowName(minutes: -300) == nil)
}

@Test func aWindowWithNoLengthIsTheUsageLimit() {
    #expect(line(snapshot(primary: window(0.42, minutes: nil))) == "ChatGPT · 42 % of the usage limit")
}

/// The window that will stop the engine first is the one shown.
@Test func theLineShowsTheWindowClosestToItsLimit() {
    let fiveHour = window(0.2, minutes: 300)
    let weekly = window(0.9, minutes: 10080, resets: date(day: 8, hour: 9, minute: 0))
    #expect(line(snapshot(primary: fiveHour, secondary: weekly))
        == "ChatGPT · 90 % of the weekly limit · resets Thu 09:00")
    #expect(line(snapshot(primary: weekly, secondary: fiveHour))
        == "ChatGPT · 90 % of the weekly limit · resets Thu 09:00")
    // A tie goes to the primary.
    #expect(line(snapshot(primary: window(0.5, minutes: 300), secondary: window(0.5, minutes: 10080)))
        == "ChatGPT · 50 % of the 5-hour limit")
    // Either alone.
    #expect(line(snapshot(secondary: weekly)) == "ChatGPT · 90 % of the weekly limit · resets Thu 09:00")
}

// MARK: - No figure that was not reported

@Test func noWindowsMeansNoPercentage() {
    #expect(line(snapshot(allowed: true)) == "ChatGPT · Usage available")
    #expect(line(snapshot(allowed: nil)) == "ChatGPT · Usage not reported")
    #expect(line(nil) == "ChatGPT · No usage reported yet")
    // A fraction that is not a number is not a figure.
    #expect(line(snapshot(primary: window(.nan), allowed: nil)) == "ChatGPT · Usage not reported")
    #expect(line(snapshot(primary: window(.infinity), secondary: window(0.3, minutes: 10080)))
        == "ChatGPT · 30 % of the weekly limit")
}

@Test func percentagesAreWholeAndNeverFullUntilTheWindowIs() {
    #expect(UsageCopy.percent(0.424) == 42)
    #expect(UsageCopy.percent(0.426) == 43)
    #expect(UsageCopy.percent(0.29) == 29) // 28.999… in binary
    #expect(UsageCopy.percent(0.996) == 99)
    #expect(UsageCopy.percent(1.0) == 100)
    #expect(UsageCopy.percent(1.3) == 100)
    #expect(UsageCopy.percent(0) == 0)
    #expect(UsageCopy.percent(-0.1) == 0)
    // Total: an odd number from a provider must not be able to trap.
    #expect(UsageCopy.percent(.nan) == 0)
    #expect(UsageCopy.percent(.infinity) == 100)
    #expect(UsageCopy.percent(-.infinity) == 0)
}

// MARK: - Times

/// A reset already passed is no longer news — the window has rolled over —
/// and is left out rather than shown as the past.
@Test func aResetThatHasPassedIsLeftOut() {
    let passed = window(0.42, resets: date(day: 5, hour: 13, minute: 0))
    #expect(line(snapshot(primary: passed)) == "ChatGPT · 42 % of the 5-hour limit")
    let exactlyNow = window(0.42, resets: now)
    #expect(line(snapshot(primary: exactlyNow)) == "ChatGPT · 42 % of the 5-hour limit")
}

@Test func timesBeyondTodaySayTheDayAndBeyondAWeekTheDate() {
    let tomorrow = window(0.42, minutes: 10080, resets: date(day: 6, hour: 9, minute: 0))
    #expect(line(snapshot(primary: tomorrow)) == "ChatGPT · 42 % of the weekly limit · resets Tue 09:00")
    let later = window(0.42, minutes: 43200, resets: date(day: 20, hour: 9, minute: 0))
    #expect(line(snapshot(primary: later)) == "ChatGPT · 42 % of the 30-day limit · resets 20 Oct")
}

/// The user's clock, not a fixed one.
@Test func timesFollowTheUsersLocale() {
    let usage = snapshot(primary: window(0.42, resets: date(day: 5, hour: 14, minute: 30)))
    let american = line(usage, locale: Locale(identifier: "en_US"))
    #expect(american.hasPrefix("ChatGPT · 42 % of the 5-hour limit · resets 2:30"))
    #expect(american.contains("PM"))
}

// MARK: - A figure that is not fresh

@Test func aFigureThatIsNotFreshSaysWhenItIsFrom() {
    let usage = window(0.42, resets: date(day: 5, hour: 14, minute: 30))
    #expect(line(snapshot(primary: usage, observed: date(day: 5, hour: 14, minute: 2)))
        == "ChatGPT · 42 % of the 5-hour limit · resets 14:30 · as of 14:02")
    // Within `freshFor` it is current, and says nothing about its age.
    #expect(line(snapshot(primary: usage, observed: now.addingTimeInterval(-UsageCopy.freshFor)))
        == "ChatGPT · 42 % of the 5-hour limit · resets 14:30")
    // The limit, too, can be old news.
    #expect(line(snapshot(allowed: false, observed: date(day: 4, hour: 22, minute: 15)))
        == "ChatGPT · Usage limit reached · as of Sun 22:15")
}

// MARK: - DESIGN §9.5

@Test func theMetersWordsAreRecordedInDESIGN() throws {
    let section = try designSection95()
    let strings = [
        UsageCopy.noneYet, UsageCopy.limitReached, UsageCopy.available, UsageCopy.notReported,
        UsageCopy.share(42, of: "5-hour").replacingOccurrences(of: "42", with: "{n}")
            .replacingOccurrences(of: "5-hour", with: "{window}"),
        UsageCopy.share(42, of: nil).replacingOccurrences(of: "42", with: "{n}"),
        UsageCopy.resets("{time}"), UsageCopy.asOf("{time}"),
        "ChatGPT · 42 % of the 5-hour limit · resets 14:30",
    ]
    for string in strings {
        #expect(section.contains("`\(string)`"), "DESIGN §9.5 does not record `\(string)`")
    }
}

/// DESIGN §9.5 names every form `windowName` produces — `N-hour` included,
/// which an earlier draft left out, so `60` read as "1-hour" in the code and
/// as "60-minute" by the spec (review 2026-10-05).
@Test func everyWindowNameFormIsRecordedInDESIGN() throws {
    let section = try designSection95()
    let lengths = [60, 300, 1440, 2160, 2880, 43200, 10080, 90]
    let names = lengths.compactMap { UsageCopy.windowName(minutes: $0) }
    #expect(names.count == lengths.count)
    let forms = Set(names.map { name in
        name.first?.isNumber == true ? "N" + name.drop(while: \.isNumber) : name
    })
    #expect(forms == ["N-hour", "N-day", "N-minute", "weekly"])
    for form in forms {
        #expect(section.contains("`\(form)`"), "DESIGN §9.5 does not name the `\(form)` form")
    }
    for name in names where !["weekly", "2-day"].contains(name) {
        #expect(section.contains("`\(name)`"), "DESIGN §9.5 has no example `\(name)`")
    }
}

// MARK: - The bar (M6a, Settings › AI)

/// The bar under the line says what the line says: the same window's share,
/// rounded as the line rounds it; a full bar at the provider's limit; no bar
/// without a figure.
@Test func theBarFillsWhatTheLineSays() {
    let usage = snapshot(primary: window(0.42), secondary: window(0.17, minutes: 10080))
    #expect(UsageCopy.fraction(usage) == 0.42)
    #expect(line(usage).contains("42 %"))
    // The window closest to its limit fills it, as it is the one named.
    #expect(UsageCopy.fraction(snapshot(primary: window(0.1), secondary: window(0.61, minutes: 10080))) == 0.61)
    // Never full while the line says the window is not.
    #expect(UsageCopy.fraction(snapshot(primary: window(0.999))) == 0.99)
    // The provider's word beats the numbers.
    #expect(UsageCopy.fraction(snapshot(primary: window(0.1), allowed: false)) == 1)
    #expect(UsageCopy.fraction(snapshot(allowed: nil, reached: true)) == 1)
    // No figure, no bar.
    #expect(UsageCopy.fraction(nil) == nil)
    #expect(UsageCopy.fraction(snapshot(allowed: true)) == nil)
    #expect(UsageCopy.fraction(snapshot(primary: window(.nan))) == nil)
}
