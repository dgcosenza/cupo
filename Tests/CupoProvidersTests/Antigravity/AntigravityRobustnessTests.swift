import Foundation
import Testing
import CupoTestSupport
@testable import CupoCore
@testable import CupoProviders

/// Mistyped, null, out-of-range and deeply nested answers. Each one degrades the reading or fails with the
/// specified sentence; none may trap.
@Suite struct AntigravityRobustnessTests {
    private let provider = AntigravityProvider()
    private let unreadable = "The Antigravity CLI returned an answer Cupo could not read."
    private let noQuota = "Antigravity reported no quota for this account."

    /// Runs `fetchUsage` against a successful run whose stdout is `stdout`.
    private func fetch(_ stdout: String) async throws -> ProviderReading {
        let rig = AntigravityRig(answer: { _, _ in ProcessOutput(exitCode: 0, stdout: Data(stdout.utf8)) })
        return try await provider.fetchUsage(for: AgentAccount(name: "Antigravity", provider: .antigravity), in: rig.environment)
    }

    /// The `ProviderError` that `fetchUsage` throws for `stdout`, or `nil` when it reads the answer.
    private func failure(_ stdout: String) async -> ProviderError? {
        do {
            _ = try await fetch(stdout)
            return nil
        } catch let error as ProviderError {
            return error
        } catch {
            return nil
        }
    }

    /// A successful `/usage` answer whose groups are the raw JSON text `groups`.
    private func answer(groups: String) -> String {
        #"{"status":"SUCCESS","command":{"data":{"groups":"# + groups + #"}}}"#
    }

    /// A successful answer with one group named "Models" holding the raw JSON text `buckets`.
    private func answer(buckets: String) -> String {
        answer(groups: #"[{"name":"Models","buckets":"# + buckets + #"}]"#)
    }

    // MARK: Numbers out of range

    @Test func remainingFractionOutsideTheNumberRangeDropsOnlyThatBucket() async throws {
        let stdout = answer(buckets: #"[{"id":"huge","window":"weekly","remaining_fraction":1e400},{"id":"ok","window":"weekly","remaining_fraction":0.5}]"#)
        let reading = try await fetch(stdout)
        #expect(reading.windows.map(\.id) == ["ok"])
    }

    @Test func remainingFractionGivenAsOutOfRangeTextDropsThatBucket() async throws {
        let stdout = answer(buckets: #"[{"id":"text","window":"weekly","remaining_fraction":"1e400"},{"id":"ok","window":"weekly","remaining_fraction":0.5}]"#)
        let reading = try await fetch(stdout)
        #expect(reading.windows.map(\.id) == ["ok"])
    }

    @Test func remainingFractionTooSmallToRepresentIsReadAsExhausted() async throws {
        let stdout = answer(buckets: #"[{"id":"tiny","window":"weekly","remaining_fraction":1e-400}]"#)
        let reading = try await fetch(stdout)
        let window = try #require(reading.windows.first)
        #expect(window.usedFraction == 1)
    }

    @Test func remainingFractionFarOutsideZeroToOneIsClamped() async throws {
        let stdout = answer(buckets: #"[{"id":"big","window":"weekly","remaining_fraction":1152921504606846976},{"id":"neg","window":"weekly","remaining_fraction":-1152921504606846976}]"#)
        let reading = try await fetch(stdout)
        #expect(reading.windows.map(\.usedFraction) == [0, 1])
    }

    @Test func resetTimeOutsideTheNumberRangeLeavesTheResetUnknown() async throws {
        let stdout = answer(buckets: #"[{"id":"w","window":"weekly","remaining_fraction":0.5,"reset_time":1e400}]"#)
        let reading = try await fetch(stdout)
        let window = try #require(reading.windows.first)
        #expect(window.resetsAt == nil)
        #expect(window.usedFraction == 0.5)
        #expect(window.note == nil)
    }

    @Test func hugeResetTimeIsReadWithoutTrapping() async throws {
        let stdout = answer(buckets: #"[{"id":"w","window":"weekly","remaining_fraction":0.5,"reset_time":1e300}]"#)
        let reading = try await fetch(stdout)
        let window = try #require(reading.windows.first)
        #expect(window.usedFraction == 0.5)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1e300 / 1_000))
    }

    @Test func resetTimeWithMoreFractionDigitsThanTheParserKeepsIsLeftUnknown() async throws {
        let stdout = answer(buckets: #"[{"id":"w","window":"weekly","remaining_fraction":0.5,"reset_time":"2026-10-16T12:09:31.1234567890Z"}]"#)
        let reading = try await fetch(stdout)
        let window = try #require(reading.windows.first)
        #expect(window.resetsAt == nil)
        #expect(window.usedFraction == 0.5)
    }

    // MARK: Mistyped values

    @Test func numericWindowValueIsCustomAndNumericNameFallsBackToTheId() async throws {
        let stdout = answer(buckets: #"[{"id":"n","name":42,"window":7,"remaining_fraction":0.5}]"#)
        let reading = try await fetch(stdout)
        let window = try #require(reading.windows.first)
        #expect(window.kind == .custom)
        #expect(window.title == "n")
        #expect(window.duration == nil)
    }

    @Test func disabledAsTextIsNotTheBooleanTrue() async throws {
        let stdout = answer(buckets: #"[{"id":"w","window":"weekly","remaining_fraction":0.5,"disabled":"true"}]"#)
        let reading = try await fetch(stdout)
        let window = try #require(reading.windows.first)
        #expect(window.isDisabled == false)
        #expect(window.note == nil)
    }

    @Test func nameAndIdThatAreNotTextFallBackToTheGroupAndWindow() async throws {
        let stdout = answer(buckets: #"[{"id":7,"name":null,"window":"daily","remaining_fraction":0.5}]"#)
        let reading = try await fetch(stdout)
        let window = try #require(reading.windows.first)
        #expect(window.id == "Models-daily")
        #expect(window.kind == .daily)
    }

    // MARK: Null, missing and non-array structures

    @Test func nonObjectGroupEntriesAreIgnored() async throws {
        let stdout = answer(groups: #"[null,3,"x",[],{"name":"Models","buckets":[{"id":"ok","window":"weekly","remaining_fraction":0.5}]}]"#)
        let reading = try await fetch(stdout)
        #expect(reading.windows.map(\.id) == ["ok"])
    }

    @Test func bucketsThatAreNullOrNotAnArrayContributeNoWindow() async {
        let stdout = answer(groups: #"[{"name":"A","buckets":null},{"name":"B","buckets":{"id":"x"}}]"#)
        let error = await failure(stdout)
        #expect(error == .unavailable(noQuota))
    }

    @Test func nonObjectCommandIsUnreadable() async {
        let error = await failure(#"{"status":"SUCCESS","command":"usage"}"#)
        #expect(error == .invalidResponse(unreadable))
    }

    @Test func groupsAsAnObjectIsUnreadable() async {
        let error = await failure(#"{"status":"SUCCESS","command":{"data":{"groups":{"0":{"name":"Models"}}}}}"#)
        #expect(error == .invalidResponse(unreadable))
    }

    @Test func nullStatusIsUnreadable() async {
        let error = await failure(#"{"status":null,"command":{"data":{"groups":[]}}}"#)
        #expect(error == .invalidResponse(unreadable))
    }

    // MARK: Nesting and extra fields

    @Test func nestingBeyondTheParserLimitIsUnreadableNotACrash() async {
        let deep = String(repeating: "[", count: 300) + String(repeating: "]", count: 300)
        let stdout = answer(buckets: #"[{"id":"w","window":"weekly","remaining_fraction":0.5,"extra":"# + deep + #"}]"#)
        let error = await failure(stdout)
        #expect(error == .invalidResponse(unreadable))
    }

    @Test func unknownFieldsAnywhereAreIgnored() async throws {
        let stdout = #"{"status":"SUCCESS","new_field":{"deep":{"x":[1,2,3]}},"command":{"name":"usage","extra":null,"data":{"groups":[{"name":"Models","extra":true,"buckets":[{"id":"w","window":"weekly","remaining_fraction":0.25,"unknown":[null]}]}]}}}"#
        let reading = try await fetch(stdout)
        #expect(reading.windows.map(\.id) == ["w"])
        #expect(reading.windows.first?.usedFraction == 0.75)
    }
}
