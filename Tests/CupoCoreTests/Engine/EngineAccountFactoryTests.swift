import Foundation
import Testing
@testable import CupoCore

@Suite struct EngineAccountFactoryTests {
    let now = EngineFixtures.start
    let later = EngineFixtures.start.addingTimeInterval(3600)

    func named(_ name: String, sortIndex: Int = 0, createdAt: Date? = nil) -> AgentAccount {
        EngineFixtures.account(name, sortIndex: sortIndex, createdAt: createdAt ?? now)
    }

    @Test func uniqueNameAddsTheFirstFreeSuffix() {
        #expect(AccountFactory.uniqueName(base: "Codex", existing: []) == "Codex")
        #expect(AccountFactory.uniqueName(base: "Codex", existing: [named("Codex")]) == "Codex 2")
        #expect(AccountFactory.uniqueName(base: "Codex", existing: [named("Codex"), named("Codex 2")]) == "Codex 3")
        #expect(AccountFactory.uniqueName(base: "Codex", existing: [named("Codex 2")]) == "Codex")
    }

    @Test func makeAccountNamesAndPlacesTheNewAccountLast() {
        let existing = [named("Codex", sortIndex: 0), named("Grok Bot", sortIndex: 4)]
        let made = AccountFactory.makeAccount(kind: .codex, existing: existing, now: later)
        #expect(made.name == "Codex 2")
        #expect(made.provider == .codex)
        #expect(made.sortIndex == 5)
        #expect(made.createdAt == later)
        #expect(made.isEnabled)
        #expect(made.manualWindows.isEmpty)
    }

    @Test func aManualAccountStartsWithAFiveHourAndAWeeklyWindow() {
        let made = AccountFactory.makeAccount(kind: .manual, existing: [], now: now)
        #expect(made.name == "Custom Agent")
        #expect(made.manualWindows.map(\.title) == ["5-hour window", "Weekly"])
        #expect(made.manualWindows.map(\.kind) == [.fiveHour, .weekly])
        #expect(made.manualWindows.map(\.periodSeconds) == [18_000, 604_800])
        #expect(made.manualWindows.map(\.anchor) == [now.addingTimeInterval(18_000), now.addingTimeInterval(604_800)])
        #expect(made.manualWindows.map(\.usedPercent) == [0, 0])
        // The usage is not entered yet, so the windows say so until the user enters it.
        #expect(made.manualWindows.allSatisfy { $0.usedUpdatedAt == ManualWindow.neverEntered })
        #expect(made.manualWindows.allSatisfy { !$0.hasEnteredUsage })
    }

    @Test func theGeminiAppStartsWithTheSameTwoWindowsAsTheCustomAgent() {
        let made = AccountFactory.makeAccount(kind: .geminiApp, existing: [], now: now)
        #expect(made.name == "Gemini")
        #expect(made.manualWindows.map(\.title) == ["5-hour window", "Weekly"])
        #expect(made.manualWindows.map(\.anchor) == [now.addingTimeInterval(18_000), now.addingTimeInterval(604_800)])
        #expect(made.manualWindows.allSatisfy { $0.usedUpdatedAt == ManualWindow.neverEntered })
    }

    @Test func onlyTheHandMaintainedKindsGetManualWindows() {
        for kind in ProviderKind.allCases {
            let made = AccountFactory.makeAccount(kind: kind, existing: [], now: now)
            let expected = ProviderCatalog.descriptor(for: kind).isManuallyTracked ? 2 : 0
            #expect(made.manualWindows.count == expected, "\(kind.rawValue)")
        }
    }

    @Test func duplicateCopiesEverythingButIdentityAndCreationTime() {
        let window = ManualWindow(title: "Weekly", kind: .weekly, periodSeconds: 604_800, anchor: now,
                                  usedPercent: 40, usedUpdatedAt: now)
        var original = EngineFixtures.account("Codex", enabled: false, sortIndex: 2,
                                              settings: ["homePath": "~/.codex-2"], manualWindows: [window])
        original.notes = "Work profile"
        original.tintHex = "#112233"
        let copy = AccountFactory.duplicate(original, existing: [original], now: later)
        #expect(copy.id != original.id)
        #expect(copy.name == "Codex copy")
        #expect(copy.createdAt == later)
        #expect(copy.isEnabled == false)
        #expect(copy.notes == "Work profile")
        #expect(copy.tintHex == "#112233")
        #expect(copy.settings == original.settings)
        #expect(copy.manualWindows.count == 1)
        #expect(copy.manualWindows[0].id != window.id)
        #expect(copy.manualWindows[0].title == "Weekly")
        #expect(copy.manualWindows[0].usedPercent == 40)
    }

    @Test func duplicateNameIsMadeUnique() {
        let original = named("Codex")
        let copy = AccountFactory.duplicate(original, existing: [original, named("Codex copy")], now: later)
        #expect(copy.name == "Codex copy 2")
    }

    @Test func normalizedSortsBySortIndexThenCreationTimeThenInputOrder() {
        let a = named("A", sortIndex: 7, createdAt: now)
        let b = named("B", sortIndex: 2, createdAt: now.addingTimeInterval(50))
        let c = named("C", sortIndex: 2, createdAt: now.addingTimeInterval(10))
        let d = named("D", sortIndex: 2, createdAt: now.addingTimeInterval(10))
        let result = AccountFactory.normalized([a, b, c, d])
        #expect(result.map(\.name) == ["C", "D", "B", "A"])
        #expect(result.map(\.sortIndex) == [0, 1, 2, 3])
    }
}

@Suite struct EngineArrayMoveTests {
    let letters = ["A", "B", "C", "D"]

    @Test func movesFollowTheSwiftUIListSemantics() {
        let cases: [(IndexSet, Int, [String])] = [
            (IndexSet([0]), 2, ["B", "A", "C", "D"]),
            (IndexSet([1]), 0, ["B", "A", "C", "D"]),
            (IndexSet([0]), 4, ["B", "C", "D", "A"]),
            (IndexSet([3]), 0, ["D", "A", "B", "C"]),
            (IndexSet([0, 1]), 3, ["C", "A", "B", "D"]),
            (IndexSet([0, 2]), 4, ["B", "D", "A", "C"]),
            (IndexSet([1, 3]), 1, ["A", "B", "D", "C"]),
            (IndexSet([2]), 2, ["A", "B", "C", "D"]),
            (IndexSet([1]), 2, ["A", "B", "C", "D"]),
            (IndexSet([0]), 99, ["B", "C", "D", "A"]),
        ]
        for (source, destination, expected) in cases {
            var list = letters
            list.cupoMove(fromOffsets: source, toOffset: destination)
            #expect(list == expected)
        }
    }

    @Test func offsetsOutsideTheArrayAreIgnored() {
        var list = letters
        list.cupoMove(fromOffsets: IndexSet([7]), toOffset: 0)
        #expect(list == letters)
        list.cupoMove(fromOffsets: IndexSet(), toOffset: 0)
        #expect(list == letters)
    }
}
