import Testing
import CupoCore
@testable import CupoUI

@Suite("Menu bar account content")
struct MenuBarAccountContentTests {
    private let account = MenuBarFixture.account("Codex", .codex)

    private func line(_ text: String, symbol: String? = nil, attention: Bool = false) -> MenuBarStatusLine {
        MenuBarStatusLine(text: text, symbol: symbol, needsAttention: attention)
    }

    @Test("An agent with no reading yet shows that it is loading")
    func loadingWithoutASnapshot() {
        #expect(MenuBarAccountContent.make(snapshot: nil, windows: []) == .loading)
    }

    @Test("A healthy agent shows its windows with no note")
    func healthyWindows() {
        let windows = [MenuBarFixture.window(used: 0.2), MenuBarFixture.window("weekly", kind: .weekly, title: "Weekly", used: 0.4)]
        let content = MenuBarAccountContent.make(snapshot: MenuBarFixture.snapshot(for: account, windows: windows), windows: windows)
        guard case .windows(let groups, let staleNote) = content else {
            Issue.record("A healthy agent with windows should show them.")
            return
        }
        #expect(staleNote == nil)
        #expect(groups.count == 1)
        #expect(groups.first?.name == nil)
        #expect(groups.first?.windows.map(\.id) == ["five_hour", "weekly"])
    }

    @Test("Windows keep the order of their groups, and the shorter window of each group comes first")
    func groupsKeepTheirOrder() {
        let windows = [
            MenuBarFixture.window("weekly-gem", kind: .weekly, title: "Weekly", group: "Gemini Models", used: 0.6),
            MenuBarFixture.window("five-plain", used: 0.1),
            MenuBarFixture.window("five-gem", group: "Gemini Models", used: 0.2),
        ]
        let content = MenuBarAccountContent.make(snapshot: MenuBarFixture.snapshot(for: account, windows: windows), windows: windows)
        guard case .windows(let groups, _) = content else {
            Issue.record("An agent with grouped windows should show them.")
            return
        }
        #expect(groups.map(\.name) == ["Gemini Models", nil])
        #expect(groups.first?.windows.map(\.id) == ["five-gem", "weekly-gem"])
        #expect(groups.last?.windows.map(\.id) == ["five-plain"])
    }

    @Test("An agent that reports no window while healthy says so in one line")
    func healthyWithoutWindows() {
        let content = MenuBarAccountContent.make(snapshot: MenuBarFixture.snapshot(for: account), windows: [])
        #expect(content == .message(line("No usage windows reported.")))
    }

    @Test("A sign-in problem replaces the windows with its message and the sign-in symbol")
    func signInProblem() {
        let status = SnapshotStatus.needsAuthentication("Run codex login to see your limits.")
        let content = MenuBarAccountContent.make(snapshot: MenuBarFixture.snapshot(for: account, status: status), windows: [])
        #expect(content == .message(line("Run codex login to see your limits.",
                                         symbol: "person.crop.circle.badge.exclamationmark", attention: true)))
    }

    @Test("An unavailable agent gives its reason with a quiet symbol, since the user need not act")
    func unavailable() {
        let status = SnapshotStatus.unavailable("This plan has no usage limits.")
        let content = MenuBarAccountContent.make(snapshot: MenuBarFixture.snapshot(for: account, status: status), windows: [])
        #expect(content == .message(line("This plan has no usage limits.", symbol: "minus.circle", attention: false)))
    }

    @Test("A failed refresh keeps its windows and notes the failure above them")
    func failedRefreshKeepsWindows() {
        let windows = [MenuBarFixture.window(used: 0.7)]
        let status = SnapshotStatus.failed("The provider asked Cupo to wait 120 seconds before retrying.")
        let content = MenuBarAccountContent.make(snapshot: MenuBarFixture.snapshot(for: account, status: status, windows: windows),
                                                 windows: windows)
        guard case .windows(let groups, let staleNote) = content else {
            Issue.record("A failed refresh with earlier windows should keep them.")
            return
        }
        #expect(groups.first?.windows.map(\.id) == ["five_hour"])
        #expect(staleNote == line("The provider asked Cupo to wait 120 seconds before retrying.",
                                  symbol: "exclamationmark.triangle.fill", attention: true))
    }

    @Test("A failure with no earlier windows shows only the failure")
    func failureWithoutWindows() {
        let status = SnapshotStatus.failed("The request timed out.")
        let content = MenuBarAccountContent.make(snapshot: MenuBarFixture.snapshot(for: account, status: status), windows: [])
        #expect(content == .message(line("The request timed out.", symbol: "exclamationmark.triangle.fill", attention: true)))
    }

    @Test("A failure whose message is blank still says that it failed")
    func blankFailureMessage() {
        let status = SnapshotStatus.failed("   ")
        let content = MenuBarAccountContent.make(snapshot: MenuBarFixture.snapshot(for: account, status: status), windows: [])
        #expect(content == .message(line("Cupo could not update this agent.", symbol: "exclamationmark.triangle.fill",
                                         attention: true)))
    }
}
