import Foundation
import CupoCore

/// A plain-text report about one agent for a bug report. It names the provider, the state of the reading and each window,
/// and it leaves out every sign-in, account label and note: the report is made to be pasted into an issue.
enum AgentDiagnostics {
    /// The report for `account` and its latest `snapshot`, as projected at `now`.
    static func make(account: AgentAccount, snapshot: UsageSnapshot?, now: Date,
                     appVersion: String) -> String {
        let descriptor = ProviderCatalog.descriptor(for: account.provider)
        var lines: [String] = []
        lines.append("Cupo diagnostics")
        lines.append("Version: \(appVersion)")
        lines.append("Generated: \(now.ISO8601Format())")
        lines.append("")
        lines.append("Agent: \(account.name)")
        lines.append("Provider: \(account.provider.rawValue) (\(descriptor.vendor))")
        lines.append("Tracked: \(account.isEnabled ? "enabled" : "paused")")
        lines.append("Status: \(statusText(snapshot?.status))")
        if let plan = snapshot?.planName, !plan.isEmpty {
            lines.append("Plan: \(plan)")
        }
        if let snapshot {
            lines.append("Source: \(snapshot.source.rawValue)")
            lines.append("Fetched: \(snapshot.fetchedAt.ISO8601Format())")
            lines.append("Last success: \(snapshot.lastSuccessAt?.ISO8601Format() ?? "none")")
        } else {
            lines.append("Source: never read")
        }

        let windows = (snapshot?.windows ?? []).map { $0.projected(at: now) }
        lines.append("Windows (\(windows.count)):")
        for window in windows {
            lines.append(windowLine(window))
        }
        lines.append("")
        lines.append("No sign-in token, account label or note is included.")
        // A last pass over the whole report: an agent name or a status sentence supplied by a provider could still carry
        // a credential-shaped value, and this text is made to be pasted into an issue.
        return SecretRedactor.redact(lines.joined(separator: "\n") + "\n")
    }

    /// The app’s own version line: "1.0.0 (12)" for a bundle, or "Development build" for a bare executable.
    static var appVersion: String {
        let short = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let short, !short.isEmpty else { return "Development build" }
        guard let build, !build.isEmpty else { return short }
        return "\(short) (\(build))"
    }

    private static func statusText(_ status: SnapshotStatus?) -> String {
        guard let status else { return "never read" }
        switch status {
        case .ok:
            return "OK"
        case .needsAuthentication(let message):
            return "needs sign-in — \(message)"
        case .unavailable(let message):
            return "unavailable — \(message)"
        case .failed(let message):
            return "failed — \(message)"
        }
    }

    private static func windowLine(_ window: QuotaWindow) -> String {
        let used = percent(window.usedFraction)
        let left = percent(1 - window.usedFraction)
        let reset = window.resetsAt?.ISO8601Format() ?? "unknown"
        let state = window.isDisabled ? "disabled" : (window.hasCurrentReading ? "current" : "no current reading")
        return "- \(window.id) | \(window.title) | used \(used) | left \(left) | resets \(reset) | \(state)"
    }

    private static func percent(_ fraction: Double) -> String {
        String(format: "%.1f%%", locale: Locale(identifier: "en_US_POSIX"), fraction * 100)
    }
}
