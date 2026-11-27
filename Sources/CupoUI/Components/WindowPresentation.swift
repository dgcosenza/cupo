import Foundation
import SwiftUI
import CupoCore

/// The text and numbers a window gauge or row shows at one moment. They come from the window as projected at that
/// moment, so a reset that has passed shows as a window without a current reading instead of a stale number.
struct WindowPresentation: Equatable {
    /// The window title, a Core string. Views show it through `titleKey`, which keeps the characters the user typed.
    let title: String
    /// The headline numeral in the display mode, such as "78%". An em dash stands for a window without a current reading,
    /// a disabled window, and a window whose usage has never been entered: none of them has a percentage to show.
    let value: String
    /// "left" or "used"; empty when the headline is a dash.
    let caption: String
    /// The line under the title: the window’s note while it has no current reading, otherwise the countdown or the
    /// provider’s note for a window without a reset time.
    let statusLine: String
    /// The reset countdown under the note, for a window without a current reading whose reset time is known. `nil` otherwise.
    let resetLine: String?
    /// The absolute reset time, such as "Today 17:49", when the reset time is known. A disabled window has none: its line
    /// is "Not applicable right now", and a clock time under it would suggest a limit that does not apply.
    let absoluteTime: String?
    /// The used fraction after projection, `0...1`. Zero for a window without a current reading, where it means unknown.
    let usedFraction: Double
    /// The share the gauge draws: the share left in the remaining display mode, the share used in the used display mode.
    /// Zero for a window without a current reading, where no share is known.
    let gaugeFraction: Double
    let isDisabled: Bool
    /// `true` when the window has a current reading, so its percentage and its severity are real.
    let hasReading: Bool
    /// The token figures of the window, such as "≈ 2.5M tokens left · 14.2M used on this Mac", or `nil` when it has none.
    let tokenLine: String?
    /// `true` while the reset is an hour or more away: the countdown then changes by the minute, and its figures roll.
    let countsDownByMinute: Bool
    /// The sentence VoiceOver reads for the whole window.
    let accessibilityLabel: String
    /// The display mode the headline was written in.
    let mode: UsageDisplayMode

    /// The colour of the headline numeral. The remaining display mode shows a share left, which is green while any
    /// share remains and the exhausted red at 0%; the used display mode, a dash and a disabled window keep the primary
    /// colour.
    var headlineColor: Color {
        guard mode == .remaining, hasReading, !isDisabled else { return .primary }
        return usedFraction < 1 ? .green : SeverityStyle.color(for: .exhausted)
    }

    /// The colour of the gauge arc or bar: green while the remaining display mode shows a share left, red at 0% left,
    /// the severity colour in the used display mode, and secondary when disabled or without a reading.
    let gaugeColor: Color

    /// The colour of the gauge track, or `nil` for the neutral track. At 0% left the remaining display mode paints the
    /// empty ring red, so the exhausted state reads from the ring itself as well as from its numeral.
    let gaugeTrackColor: Color?

    /// The title as view text. A title the user typed is shown exactly as typed, so its Markdown characters are escaped
    /// before it is read as a localization key.
    var titleKey: LocalizedStringKey {
        LocalizedStringKey(MarkdownLiteral.escape(title))
    }

    /// - Parameters:
    ///   - window: the window to present; a reset time that has passed is presented as a window without a current reading.
    ///   - mode: whether the headline shows the share left or the share used.
    ///   - locale: the locale every clock time is written with, which the callers take from the user’s clock setting.
    ///   - now: the moment the presentation describes.
    init(window: QuotaWindow, mode: UsageDisplayMode, locale: Locale, now: Date) {
        let shown = window.projected(at: now)
        let reading = shown.hasCurrentReading
        let headline = PercentFormatter.headline(for: shown, mode: mode)
        // A window with no current reading has no figure to show, so it reads as a dash, as a disabled window does.
        let figure = reading ? (value: headline.value, caption: headline.caption) : (value: "—", caption: "")
        let lines = WindowPresentation.lines(for: shown, now: now, locale: locale)
        title = shown.title
        value = figure.value
        caption = figure.caption
        statusLine = lines.status
        resetLine = lines.reset
        absoluteTime = shown.isDisabled ? nil : shown.resetsAt.map { ResetDescriber.absolute($0, now: now, locale: locale) }
        usedFraction = GaugeFill.arcFraction(usedFraction: shown.usedFraction, hasReading: reading)
        gaugeFraction = GaugeFill.arcFraction(
            usedFraction: mode == .remaining ? 1 - shown.usedFraction : shown.usedFraction,
            hasReading: reading
        )
        isDisabled = shown.isDisabled
        hasReading = reading
        // A disabled window has no usage of its own to count, and a window without a current reading has none either.
        tokenLine = (reading && !shown.isDisabled) ? TokenSummary.line(for: shown) : nil
        // The countdown runs to the rounded reset (E4.6), so the minute-by-minute roll is judged on that instant as well.
        countsDownByMinute = !shown.isDisabled && (shown.resetsAt.map { ResetInstant.rounded($0).timeIntervalSince(now) >= 3600 } ?? false)
        accessibilityLabel = WindowPresentation.spokenLabel(
            for: shown,
            headline: figure,
            lines: lines,
            now: now
        )
        self.mode = mode
        self.gaugeColor = shown.hasCurrentReading && !shown.isDisabled
            ? (mode == .remaining ? (shown.usedFraction < 1 ? .green : .red)
                : SeverityStyle.color(for: Severity(usedFraction: shown.usedFraction)))
            : .secondary
        self.gaugeTrackColor = mode == .remaining && reading && !shown.isDisabled && shown.usedFraction >= 1
            ? .red
            : nil
    }

    /// The status line and the optional reset line of a window at `now`.
    ///
    /// A window with a current reading shows its countdown; a window with no reset time shows its note, or the countdown
    /// when it has none. A disabled window reads "Not applicable right now". A window without a current reading shows its
    /// note first, because the note says why nothing is known, and the countdown beneath it says when it next resets.
    static func lines(for window: QuotaWindow, now: Date, locale: Locale) -> (status: String, reset: String?) {
        guard showsNoteFirst(window) else {
            return (statusLine(for: window, now: now, locale: locale), nil)
        }
        let note = window.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard window.resetsAt != nil else { return (note, nil) }
        return (note, ResetDescriber.line(for: window, now: now, locale: locale))
    }

    /// The line under the title for a window with a current reading, or one that is disabled or has no reset: the provider’s
    /// note when it has no reset time, otherwise the Core’s one-line description of the reset.
    static func statusLine(for window: QuotaWindow, now: Date, locale: Locale) -> String {
        if let note = replacingNote(for: window) {
            return note
        }
        return ResetDescriber.line(for: window, now: now, locale: locale)
    }

    /// `true` when the window has no current reading and a note that says so: the note is then the line under its title.
    /// A disabled window is never presented this way, because its own line says that it does not apply.
    static func showsNoteFirst(_ window: QuotaWindow) -> Bool {
        !window.hasCurrentReading && !window.isDisabled && nonBlankNote(window) != nil
    }

    /// Whether the window’s text changes as its countdown runs: it has a reset time and is not disabled. A disabled
    /// window or one without a reset time reads the same at every moment, so it needs no timeline.
    static func drivesCountdown(_ window: QuotaWindow) -> Bool {
        window.resetsAt != nil && !window.isDisabled
    }

    /// One sentence for speech, such as "5-hour window, 78 percent left, resets in 4 hours 5 minutes". A window without a
    /// current reading is spoken as its name, its note and, when its reset is known, the countdown, such as
    /// "5-hour window, not entered yet, resets in 2 hours". A disabled window is spoken as its name and why it does not apply.
    static func spokenLabel(for window: QuotaWindow, headline: (value: String, caption: String),
                            lines: (status: String, reset: String?), now: Date) -> String {
        let name = String(localized: String.LocalizationValue(window.title))
        if window.isDisabled {
            return spokenDisabledLabel(name: name, window: window)
        }
        if !window.hasCurrentReading {
            return spokenUnreadLabel(name: name, lines: lines, window: window, now: now)
        }
        let percent = spokenNumber(headline.value)
        if let resetsAt = window.resetsAt {
            return String(localized: "\(name), \(percent) percent \(headline.caption), \(spokenReset(resetsAt, now: now))")
        }
        let spokenStatus = String(localized: String.LocalizationValue(lines.status))
        return String(localized: "\(name), \(percent) percent \(headline.caption), \(spokenStatus)")
    }

    /// The spoken form of a window without a current reading: its status, and the countdown when there is one to speak.
    private static func spokenUnreadLabel(name: String, lines: (status: String, reset: String?),
                                          window: QuotaWindow, now: Date) -> String {
        let spokenStatus = String(localized: String.LocalizationValue(lines.status))
        guard lines.reset != nil, let resetsAt = window.resetsAt else {
            return String(localized: "\(name), \(spokenStatus)")
        }
        return String(localized: "\(name), \(spokenStatus), \(spokenReset(resetsAt, now: now))")
    }

    /// The spoken reset of a window whose reset is known: "resets in 4 hours 5 minutes", or "resets now" once the reset has come.
    /// The instant is the rounded one (`ResetInstant`), so the words say what the visible countdown and clock time show.
    static func spokenReset(_ resetsAt: Date, now: Date) -> String {
        let reset = ResetInstant.rounded(resetsAt)
        guard reset > now else {
            return String(localized: "resets now")
        }
        let countdown = CountdownFormatter.string(from: now, to: reset, style: .spoken)
        return String(localized: "resets in \(countdown)")
    }

    /// The headline numeral as it is read aloud: "78%" becomes "78", and the two open-ended values become words.
    static func spokenNumber(_ headline: String) -> String {
        switch headline {
        case "<1%": return String(localized: "less than 1")
        case ">99%": return String(localized: "more than 99")
        default: return headline.replacingOccurrences(of: "%", with: "")
        }
    }

    /// The provider’s note when it replaces the reset line: the window has no reset time and the note is not blank.
    private static func replacingNote(for window: QuotaWindow) -> String? {
        guard window.resetsAt == nil else { return nil }
        return nonBlankNote(window)
    }

    /// The window’s note when it contains something other than whitespace.
    private static func nonBlankNote(_ window: QuotaWindow) -> String? {
        guard let note = window.note, !isBlank(note) else { return nil }
        return note
    }

    /// A disabled window spoken as its name and its status: the provider’s note, or "not applicable right now".
    private static func spokenDisabledLabel(name: String, window: QuotaWindow) -> String {
        guard let note = replacingNote(for: window) else {
            return String(localized: "\(name), not applicable right now")
        }
        let spokenNote = String(localized: String.LocalizationValue(note))
        return String(localized: "\(name), \(spokenNote)")
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
