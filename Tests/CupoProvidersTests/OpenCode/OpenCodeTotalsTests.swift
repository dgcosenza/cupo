import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// Reading the one row of the usage statement: the fixture row, an empty answer, every answer that is unreadable, and the
/// models column.
@Suite struct OpenCodeTotalsTests {
    private let unreadable = ProviderError.invalidResponse(OpenCodeMessages.databaseUnreadable)

    @Test func theFixtureRowBecomesTheExpectedTotals() throws {
        let totals = try OpenCodeTotals.read(sqliteOutput: Data(OpenCodeFixtures.usageRow.utf8))
        #expect(totals.fiveHours == OpenCodeSpan(tokens: 1_250_000, cost: 0.42))
        #expect(totals.today == OpenCodeSpan(tokens: 4_300_000, cost: 1.37))
        #expect(totals.week == OpenCodeSpan(tokens: 286_400_000, cost: 8.72))
        #expect(totals.usedOpenRouterToday)
    }

    @Test func anEmptyArrayIsZeroUsage() throws {
        let totals = try OpenCodeTotals.read(sqliteOutput: Data("[]".utf8))
        #expect(totals == OpenCodeTotals.zero)
    }

    @Test func noOutputAtAllIsZeroUsage() throws {
        let totals = try OpenCodeTotals.read(sqliteOutput: Data("\n".utf8))
        #expect(totals == OpenCodeTotals.zero)
    }

    @Test func malformedJSONIsUnreadable() {
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data("[{\"tokens_5h\":".utf8)) }
    }

    @Test func aNonArrayAnswerIsUnreadable() {
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data("{\"tokens_5h\":1}".utf8)) }
    }

    @Test func twoRowsAreUnreadable() {
        let row = OpenCodeFixtures.usageRow.dropFirst().dropLast()
        let answer = "[\(row),\(row)]"
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8)) }
    }

    @Test func aRowThatIsNotAnObjectIsUnreadable() {
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data("[1]".utf8)) }
    }

    @Test func aMissingColumnIsUnreadable() {
        let answer = OpenCodeFixtures.usageRow.replacingOccurrences(of: "\"tokens_week\":286400000,", with: "")
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8)) }
    }

    @Test func aNullColumnIsUnreadable() {
        let answer = OpenCodeFixtures.usageRow.replacingOccurrences(of: "\"cost_today\":1.37", with: "\"cost_today\":null")
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8)) }
    }

    @Test func aNegativeTokenCountIsUnreadable() {
        let answer = OpenCodeFixtures.usageRow.replacingOccurrences(of: "\"tokens_today\":4300000", with: "\"tokens_today\":-1")
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8)) }
    }

    @Test func aTokenCountOutsideTheRangeOfIntIsUnreadable() {
        let answer = OpenCodeFixtures.usageRow.replacingOccurrences(of: "\"tokens_5h\":1250000", with: "\"tokens_5h\":1e300")
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8)) }
    }

    @Test func aTokenCountWrittenAsANumberWithAFractionIsRounded() throws {
        let answer = OpenCodeFixtures.usageRow.replacingOccurrences(of: "\"tokens_5h\":1250000", with: "\"tokens_5h\":1250000.0")
        let totals = try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8))
        #expect(totals.fiveHours.tokens == 1_250_000)
    }

    @Test func aNonFiniteAnswerIsUnreadable() {
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data("[{\"tokens_5h\":NaN}]".utf8)) }
    }

    @Test func theResultIsIndependentOfTheWhitespaceAroundIt() throws {
        let totals = try OpenCodeTotals.read(sqliteOutput: Data("\n  \(OpenCodeFixtures.usageRow)  \n".utf8))
        #expect(totals.today.tokens == 4_300_000)
    }

    // MARK: The models column

    /// A row whose `models_week` column is the given JSON text, for the tests of that column.
    private func row(models: String) -> String {
        "[{\"tokens_5h\":0,\"cost_5h\":0,\"tokens_today\":0,\"cost_today\":0,\"tokens_week\":0,\"cost_week\":0,\"openrouter_today\":0,\"models_week\":\(models)}]"
    }

    @Test func theModelsOfTheFixtureRowKeepTheHeaviestFirst() throws {
        let totals = try OpenCodeTotals.read(sqliteOutput: Data(OpenCodeFixtures.usageRow.utf8))
        #expect(totals.models == [
            OpenCodeModelUse(providerID: "opencode", modelID: "nemotron-3-ultra-free", tokens: 200_000_000),
            OpenCodeModelUse(providerID: "openrouter", modelID: "nvidia/nemotron-3-super-120b-a12b:free", tokens: 86_400_000),
        ])
    }

    @Test func theModelsAreOrderedHeaviestFirstWithTiesByIdentifier() throws {
        let answer = row(models: #"[{"provider":"opencode","id":"zeta","tokens":1},{"id":"alpha","tokens":2},{"provider":"opencode","id":"beta","tokens":2}]"#)
        let totals = try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8))
        #expect(totals.models == [
            OpenCodeModelUse(providerID: nil, modelID: "alpha", tokens: 2),
            OpenCodeModelUse(providerID: "opencode", modelID: "beta", tokens: 2),
            OpenCodeModelUse(providerID: "opencode", modelID: "zeta", tokens: 1),
        ])
    }

    @Test func anEmptyModelsColumnGivesNoModels() throws {
        let totals = try OpenCodeTotals.read(sqliteOutput: Data(row(models: "[]").utf8))
        #expect(totals.models.isEmpty)
    }

    @Test func aMissingModelsColumnIsUnreadable() {
        let answer = OpenCodeFixtures.usageRow.replacingOccurrences(of: "\"models_week\"", with: "\"no_models\"")
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8)) }
    }

    @Test func aModelsColumnThatIsNotAnArrayIsUnreadable() {
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(row(models: "{}").utf8)) }
    }

    @Test func aModelsColumnThatIsAStringWithoutAnArrayIsUnreadable() {
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(row(models: "\"not json\"").utf8)) }
    }

    @Test func aModelWithoutAnIdentifierIsUnreadable() {
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(row(models: #"[{"provider":"opencode","tokens":5}]"#).utf8)) }
    }

    @Test func aDayWithAnOpenRouterMessageUsedOpenRouterToday() throws {
        let answer = row(models: "[]").replacingOccurrences(of: "\"openrouter_today\":0", with: "\"openrouter_today\":3")
        let totals = try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8))
        #expect(totals.usedOpenRouterToday)
    }

    @Test func aDayWithoutAnOpenRouterMessageDidNotUseOpenRouterToday() throws {
        #expect(try OpenCodeTotals.read(sqliteOutput: Data(row(models: "[]").utf8)).usedOpenRouterToday == false)
    }

    @Test func anOpenRouterModelOfTheWeekAloneDoesNotCountForToday() throws {
        let answer = row(models: #"[{"provider":"openrouter","id":"nvidia/nemotron-3-super-120b-a12b:free","tokens":5}]"#)
        #expect(try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8)).usedOpenRouterToday == false)
    }

    @Test func aMissingOpenRouterColumnIsUnreadable() {
        let answer = row(models: "[]").replacingOccurrences(of: "\"openrouter_today\":0,", with: "")
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(answer.utf8)) }
    }

    @Test func aModelWithoutATokenCountIsUnreadable() {
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(row(models: #"[{"provider":"opencode","id":"one"}]"#).utf8)) }
    }

    @Test func aModelWithANegativeTokenCountIsUnreadable() {
        #expect(throws: unreadable) { try OpenCodeTotals.read(sqliteOutput: Data(row(models: #"[{"provider":"opencode","id":"one","tokens":-1}]"#).utf8)) }
    }
}
