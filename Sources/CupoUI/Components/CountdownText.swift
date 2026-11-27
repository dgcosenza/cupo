import SwiftUI
import CupoCore

/// A live countdown to `date`, such as "4h 05m". Only this label re-renders, and only when its text changes.
public struct CountdownText: View {
    private let target: Date
    private let style: CountdownFormatter.Style
    @Environment(\.cupoMotion) private var motion

    /// - Parameters:
    ///   - date: the moment to count down to; a moment already past shows "now".
    ///   - style: `.compact` for the interface, `.spoken` for words.
    public init(to date: Date, style: CountdownFormatter.Style = .compact) {
        self.target = date
        self.style = style
    }

    public var body: some View {
        TimelineView(CountdownSchedule(target: target)) { context in
            Text(LocalizedStringKey(CountdownFormatter.string(from: context.date, to: target, style: style)))
                .monospacedDigit()
                .contentTransition(CountdownText.roll(
                    remaining: target.timeIntervalSince(context.date),
                    allowsMovement: motion.allowsMovement
                ) == .byMinute ? .numericText(countsDown: true) : .identity)
                // VoiceOver reads the spoken form ("4 hours 5 minutes") rather than the abbreviated "4h 05m".
                .accessibilityLabel(CountdownFormatter.string(from: context.date, to: target, style: .spoken))
        }
        // A moved target starts a new schedule from now, rather than continuing the old one’s ticks.
        .id(target)
    }

    /// How a countdown’s figures change from one text to the next.
    enum Roll: Equatable {
        /// The text changes at once: under an hour it carries seconds and ticks every second, and a roll each second would be noise.
        case none
        /// The figures roll to the new minute, for text of an hour or more, when movement is allowed.
        case byMinute
    }

    /// The roll of a countdown with `remaining` seconds left. Nothing rolls when movement is not allowed.
    static func roll(remaining: TimeInterval, allowsMovement: Bool) -> Roll {
        guard allowsMovement, remaining >= 3600 else { return .none }
        return .byMinute
    }
}

/// Ticks exactly when the countdown text to `target` changes, instead of at a fixed rate that would drift
/// off the minute and leave the label stale.
struct CountdownSchedule: TimelineSchedule {
    let target: Date

    /// The ticks from `startDate` on. The sequence ends once the target has passed and the "now" text has been drawn.
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        sequence(first: startDate) { previous in
            guard previous < target else { return nil }
            return CountdownSchedule.nextChange(after: previous, target: target)
        }
    }

    /// The first tick after `date` at which the text changes. It lands `tickMargin` after the change so that
    /// rounding in the formatter always sees the new text.
    static func nextChange(after date: Date, target: Date) -> Date {
        let remaining = target.timeIntervalSince(date)
        let step: TimeInterval
        if remaining >= 3600 {
            step = CountdownFormatter.refreshInterval(from: date, to: target)
        } else {
            // Below an hour the text changes on whole seconds. Stepping by a flat second from an arbitrary start
            // would leave the label up to a second behind, so the step runs to the next whole second instead.
            step = remaining - (remaining.rounded(.up) - 1)
        }
        return date.addingTimeInterval(step + tickMargin)
    }

    /// The delay past each change point, in seconds.
    static let tickMargin: TimeInterval = 0.01
}
