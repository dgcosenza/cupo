import Foundation
import Testing
import CupoCore
@testable import CupoUI

@Suite("Agent diagnostics report")
struct AgentDiagnosticsTests {
    private let now = Date(timeIntervalSince1970: 1_791_734_000)

    private func account(notes: String = "") -> AgentAccount {
        AgentAccount(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
            name: "Codex Work",
            provider: .codex,
            notes: notes,
            createdAt: now
        )
    }

    private func snapshot(status: SnapshotStatus = .ok, windows: [QuotaWindow]? = nil) -> UsageSnapshot {
        UsageSnapshot(
            accountID: account().id,
            fetchedAt: now,
            lastSuccessAt: now,
            status: status,
            source: .liveAPI,
            planName: "Plus",
            accountLabel: "daniel@example.com",
            windows: windows ?? [
                QuotaWindow(id: "five_hour", kind: .fiveHour, title: "5-hour window",
                            usedFraction: 0.12, resetsAt: now.addingTimeInterval(3_600))
            ]
        )
    }

    @Test func theReportNamesTheAgentProviderAndWindows() {
        let report = AgentDiagnostics.make(
            account: account(),
            snapshot: snapshot(),
            now: now,
            appVersion: "1.0.0 (12)"
        )
        #expect(report.contains("Cupo diagnostics"))
        #expect(report.contains("Version: 1.0.0 (12)"))
        #expect(report.contains("Generated: 2026-10-11T15:53:20Z"))
        #expect(report.contains("Agent: Codex Work"))
        #expect(report.contains("Provider: codex (OpenAI)"))
        #expect(report.contains("Tracked: enabled"))
        #expect(report.contains("Status: OK"))
        #expect(report.contains("Plan: Plus"))
        #expect(report.contains("Source: liveAPI"))
        #expect(report.contains("Windows (1):"))
        #expect(report.contains("- five_hour | 5-hour window | used 12.0% | left 88.0% | resets 2026-10-11T16:53:20Z | current"))
    }

    @Test func theReportLeavesOutTheAccountLabelAndTheNote() {
        let report = AgentDiagnostics.make(
            account: account(notes: "my secret note"),
            snapshot: snapshot(),
            now: now,
            appVersion: "Development build"
        )
        #expect(!report.contains("daniel@example.com"))
        #expect(!report.contains("my secret note"))
        #expect(report.contains("No sign-in token, account label or note is included."))
    }

    @Test func aFailedStatusAppearsWithItsMessage() {
        let report = AgentDiagnostics.make(
            account: account(),
            snapshot: snapshot(status: .needsAuthentication("Sign in to Codex")),
            now: now,
            appVersion: "1.0.0"
        )
        #expect(report.contains("Status: needs sign-in — Sign in to Codex"))
        #expect(report.contains("- five_hour | 5-hour window"))
    }

    @Test func anAgentThatWasNeverReadSaysSo() {
        let report = AgentDiagnostics.make(account: account(), snapshot: nil, now: now, appVersion: "1.0.0")
        #expect(report.contains("Status: never read"))
        #expect(report.contains("Source: never read"))
        #expect(report.contains("Windows (0):"))
    }

    @Test func aDisabledWindowAndAnOldReadingAreNamed() {
        let window = QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.5,
                                 resetsAt: now.addingTimeInterval(-60), isDisabled: true,
                                 reading: .current)
        let report = AgentDiagnostics.make(
            account: account(),
            snapshot: snapshot(windows: [window]),
            now: now,
            appVersion: "1.0.0"
        )
        #expect(report.contains("| resets unknown | disabled"))
    }

    @Test func pausedAgentsAreNamedPaused() {
        let paused = AgentAccount(name: "Paused", provider: .codex, isEnabled: false)
        let report = AgentDiagnostics.make(account: paused, snapshot: nil, now: now, appVersion: "1.0.0")
        #expect(report.contains("Tracked: paused"))
    }

    /// A report is pasted into an issue, so a key-shaped value in an agent name or a status sentence is masked as well.
    @Test func aCredentialInTheNameOrTheStatusIsMasked() {
        let key = "ghp_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        var named = account()
        named.name = "Work \(key)"
        let report = AgentDiagnostics.make(
            account: named,
            snapshot: snapshot(status: .failed("The request failed for \(key)")),
            now: now,
            appVersion: "1.0.0"
        )
        #expect(!report.contains(key))
        #expect(report.contains("[REDACTED]"))
        #expect(report.contains("Cupo diagnostics"))
    }
}
