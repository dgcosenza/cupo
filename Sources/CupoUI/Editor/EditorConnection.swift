import Foundation
import CupoCore

/// One window of a connection test as it reads at one moment: its summary and, when the window has a reset time, that
/// reset as a clock time.
struct ConnectionWindowLine: Equatable {
    /// For example "5-hour window — 78% left · Resets in 4h 05m".
    let summary: String
    /// For example "Today 17:49", formatted with the user’s clock setting; `nil` when the reset is unknown.
    let absoluteReset: String?

    /// The line of a window as its presentation reads, worded as the cards word it.
    static func make(_ presentation: WindowPresentation) -> ConnectionWindowLine {
        if presentation.isDisabled {
            let summary = String(localized: "\(presentation.title) — \(presentation.statusLine)")
            return ConnectionWindowLine(summary: summary, absoluteReset: nil)
        }
        let summary = String(
            localized: "\(presentation.title) — \(presentation.value) \(presentation.caption) · \(presentation.statusLine)"
        )
        return ConnectionWindowLine(summary: summary, absoluteReset: presentation.absoluteTime)
    }

    /// The line of `window` as it reads at `now`, with its clock times in `locale` and its share shown in `mode`.
    static func line(for window: QuotaWindow, now: Date, locale: Locale, mode: UsageDisplayMode) -> ConnectionWindowLine {
        make(WindowPresentation(window: window, mode: mode, locale: locale, now: now))
    }
}

/// What a connection test found, ready to display.
enum ConnectionOutcome: Equatable {
    /// The sign-in worked; the windows the provider reported, in its order. They are drawn when they are shown, so their
    /// countdowns keep running while the result stays on screen.
    case windows([QuotaWindow])
    /// The sign-in worked, but the provider reported no windows.
    case noWindows
    /// The test failed. `hint` is the agent’s sign-in instruction, given only for a sign-in problem.
    case failed(SnapshotStatus, hint: String?)

    /// The outcome of `result` for the agent described by `descriptor`.
    static func make(_ result: Result<ProviderReading, ProviderError>, descriptor: ProviderDescriptor) -> ConnectionOutcome {
        switch result {
        case .success(let reading):
            guard !reading.windows.isEmpty else { return .noWindows }
            return .windows(reading.windows)
        case .failure(let error):
            let status = SnapshotStatus(error)
            return .failed(status, hint: AgentStatusHint.make(for: status, descriptor: descriptor))
        }
    }
}

/// The state of the Test Connection control.
enum ConnectionCheck: Equatable {
    case idle
    case testing
    case finished(ConnectionOutcome)

    /// `true` while the test is running, so the control cannot start another.
    var isTesting: Bool {
        self == .testing
    }
}

/// The value stored for a data-source field as the user typed it.
enum DataSourceDraft {
    /// The text to store for a field, or `nil` when the field is empty, which removes its key.
    static func storedValue(_ text: String) -> String? {
        text.isEmpty ? nil : text
    }
}
