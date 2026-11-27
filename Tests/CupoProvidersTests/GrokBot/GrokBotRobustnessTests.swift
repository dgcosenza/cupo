import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Malformed, wrong-typed and out-of-range cache content. Each case gives the specified error or a degraded reading.
@Suite struct GrokBotRobustnessTests {
    private let unreadable = ProviderError.invalidResponse("Grok Bot’s usage cache could not be read.")
    private let noReading = ProviderError.unavailable("Grok Bot has not recorded a usage reading yet. Open Grok Bot once.")

    // MARK: Times outside the calendar are unknown

    /// A reset time that no four-digit year can state is unknown, not a date far outside the calendar.
    @Test func resetTimesOutsideTheCalendarAreUnknown() throws {
        for number in ["1e300", "-1e300", "9e15", "-86400000", "0"] {
            let reading = try readingOf(GrokBotFixtures.document(
                usage: #"{"percentUsed":30,"nextResetMs":\#(number)}"#
            ))
            let window = try #require(reading.windows.first)
            #expect(window.resetsAt == nil, "nextResetMs \(number) should be unknown")
            #expect(window.usedFraction == 0.3)
        }
    }

    /// A read time outside the calendar is unknown, so the reading carries no data date.
    @Test func readTimesOutsideTheCalendarAreUnknown() throws {
        for number in ["1e300", "-1e300", "0"] {
            let reading = try readingOf(GrokBotFixtures.document(
                usage: #"{"percentUsed":30,"nextResetMs":1792025372304}"#,
                readAtMs: number
            ))
            #expect(reading.dataAsOf == nil, "readAtMs \(number) should be unknown")
            #expect(reading.windows.first?.resetsAt == GrokBotFixtures.resetAt)
        }
    }

    /// The last second of year 9999 is still a time: the upper bound is inclusive.
    @Test func theLastSecondOfYear9999IsStillATime() throws {
        let reading = try readingOf(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"nextResetMs":253402300799000}"#
        ))
        #expect(reading.windows.first?.resetsAt == Date(timeIntervalSince1970: 253_402_300_799))
    }

    /// The first second after year 9999 is outside the calendar, so it is unknown.
    @Test func theFirstSecondAfterYear9999IsUnknown() throws {
        let reading = try readingOf(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"nextResetMs":253402300800000}"#
        ))
        #expect(reading.windows.first?.resetsAt == nil)
        #expect(reading.windows.first?.usedFraction == 0.3)
    }

    /// A reset time sent in Unix seconds is read as seconds, as `FlexibleDateParser` reads every timestamp.
    @Test func resetTimeSentInSecondsIsReadAsSeconds() throws {
        let reading = try readingOf(GrokBotFixtures.document(
            usage: #"{"percentUsed":30,"nextResetMs":1792025372}"#
        ))
        #expect(reading.windows.first?.resetsAt == Date(timeIntervalSince1970: 1_792_025_372))
    }

    // MARK: Folder listing

    /// A cache folder that exists and lists nothing has no reading yet.
    @Test func anEmptyCacheFolderHasNoReadingYet() async {
        let error = await fetchError(FolderListingFiles(listingFails: false))
        #expect(error == noReading)
    }

    /// A cache folder that exists but cannot be listed is unreadable, not a missing install.
    @Test func aCacheFolderThatCannotBeListedIsUnreadable() async {
        let error = await fetchError(FolderListingFiles(listingFails: true))
        #expect(error == unreadable)
    }

    // MARK: Wrong shapes

    /// A `kind` that is not the text "present", or a `value` that is not an object, means no reading yet.
    @Test func nonTextKindsAndNonObjectValuesMeanNoReadingYet() {
        let cases = [
            #"{"value":{"kind":1,"reading":{"usage":{"percentUsed":5}}}}"#,
            #"{"value":{"kind":true}}"#,
            #"{"value":{"kind":["present"]}}"#,
            #"{"value":{"kind":null}}"#,
            #"{"value":null}"#,
            #"{"value":[{"kind":"present"}]}"#,
            #"{"value":"present"}"#,
            #"{"value":12}"#,
            "null",
        ]
        for text in cases {
            #expect(mappingError(text) == noReading, "\(text)")
        }
    }

    /// A `reading`, `usage` or `percentUsed` that has the wrong shape, or is missing, is unreadable.
    @Test func wrongShapesOfTheReadingAreUnreadable() {
        let cases = [
            #"{"value":{"kind":"present","reading":[]}}"#,
            #"{"value":{"kind":"present","reading":"text"}}"#,
            #"{"value":{"kind":"present","reading":{"usage":[]}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":null}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":"text"}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":true}}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":[42]}}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":{"value":42}}}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":""}}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":"NaN"}}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":"Infinity"}}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":1e400}}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":null}}}}"#,
            #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":30}}"#,
            #"[{"value":{"kind":"present"}}"#,
        ]
        for text in cases {
            #expect(mappingError(text) == unreadable, "\(text)")
        }
    }

    /// Nesting deeper than the parser allows is unreadable, whether it is the whole document or one member.
    @Test func deeplyNestedCacheIsUnreadable() {
        let depth = 1_000
        let whole = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
        #expect(mappingError(whole) == unreadable)
        let member = #"{"value":{"kind":"present","reading":{"usage":{"percentUsed":30,"deep":"#
            + String(repeating: "[", count: depth) + String(repeating: "]", count: depth) + "}}}}"
        #expect(mappingError(member) == unreadable)
    }

    // MARK: Optional members of the wrong type degrade the reading

    /// A reset time that is not a number or a date text is unknown; the usage is still reported.
    @Test func nonTimeResetValuesAreUnknown() throws {
        for value in ["true", "false", "{}", "[]", "\"soon\"", "\"\""] {
            let reading = try readingOf(GrokBotFixtures.document(
                usage: #"{"percentUsed":30,"nextResetMs":\#(value)}"#
            ))
            let window = try #require(reading.windows.first)
            #expect(window.resetsAt == nil, "nextResetMs \(value) should be unknown")
            #expect(window.usedFraction == 0.3)
        }
    }

    /// A plan label that is not text is no plan; the usage is still reported.
    @Test func nonTextPlanLabelsAreNoPlan() throws {
        for value in ["5", "null", "[\"SuperGrok\"]", "{\"name\":\"SuperGrok\"}", "true"] {
            let reading = try readingOf(GrokBotFixtures.document(
                usage: #"{"percentUsed":30,"grokPlanLabel":\#(value)}"#
            ))
            #expect(reading.planName == nil, "grokPlanLabel \(value) should be no plan")
            #expect(reading.windows.first?.usedFraction == 0.3)
        }
    }

    /// A read time that is not a number or a date text leaves the data date unknown.
    @Test func nonTimeReadValuesLeaveTheDataDateUnknown() throws {
        for value in ["true", "{}", "\"yesterday\"", "\"\""] {
            let reading = try readingOf(GrokBotFixtures.document(
                usage: #"{"percentUsed":30}"#,
                readAtMs: value
            ))
            #expect(reading.dataAsOf == nil, "readAtMs \(value) should be unknown")
            #expect(reading.windows.first?.usedFraction == 0.3)
        }
    }

    // MARK: Extra members and extreme percentages

    /// Members the mapping does not use are ignored, whatever their shape.
    @Test func unmappedMembersOfAnyShapeAreIgnored() throws {
        let text = #"{"schemaVersion":3,"value":{"kind":"present","selectedTeamId":"team","extra":[1,{"deep":[null,true,"x"]}],"reading":{"usage":{"percentUsed":30,"nextResetMs":1792025372304,"unexpected":{"nested":[[]]}},"readAtMs":1791733722808,"other":null}}}"#
        let reading = try readingOf(text)
        #expect(reading.windows == [
            QuotaWindow(id: "weekly", kind: .weekly, title: "Weekly", usedFraction: 0.3, resetsAt: GrokBotFixtures.resetAt, duration: 604_800),
        ])
        #expect(reading.dataAsOf == GrokBotFixtures.readAt)
        #expect(reading.facts.isEmpty)
    }

    /// Percentages far outside 0...100 become the nearest fraction, and nothing overflows.
    @Test func extremePercentagesAreClampedToTheFraction() throws {
        let cases: [(text: String, fraction: Double)] = [
            ("1e308", 1), ("-1e308", 0), ("0", 0), ("100", 1), ("99.5", 0.995),
        ]
        for testCase in cases {
            let reading = try readingOf(GrokBotFixtures.document(
                usage: #"{"percentUsed":\#(testCase.text),"nextResetMs":1792025372304}"#
            ))
            #expect(reading.windows.first?.usedFraction == testCase.fraction, "percentUsed \(testCase.text)")
        }
    }

    // MARK: Helpers

    /// The `ProviderError` that fetching from a file system with this folder listing throws.
    private func fetchError(_ files: FolderListingFiles) async -> ProviderError? {
        let parts = TestEnvironment.make()
        let clock = parts.clock
        let environment = ProviderEnvironment(
            http: parts.http,
            files: files,
            keychain: parts.keychain,
            processes: parts.processes,
            homeDirectory: TestEnvironment.home,
            now: { clock.now }
        )
        let error = await GrokBotFixtures.thrownError {
            try await GrokBotProvider().fetchUsage(for: GrokBotFixtures.account(), in: environment)
        }
        return error as? ProviderError
    }

    private func data(_ text: String) -> Data {
        Data(text.utf8)
    }

    /// The reading that the cache text maps to.
    private func readingOf(_ text: String) throws -> ProviderReading {
        try GrokBotUsageMapper.reading(from: data(text))
    }

    /// The error that mapping the cache text throws, or `nil` when the mapping returns a reading.
    private func mappingError(_ text: String) -> ProviderError? {
        do {
            _ = try GrokBotUsageMapper.reading(from: data(text))
            return nil
        } catch {
            return error as? ProviderError
        }
    }
}

/// A file system whose `sand-client-persistence` folder exists and holds no entries, or cannot be listed.
private struct FolderListingFiles: FileAccess {
    /// When `true`, listing the folder throws, as it does for a folder the app cannot read.
    let listingFails: Bool

    func contents(of url: URL) throws -> Data {
        throw CocoaError(.fileReadNoSuchFile)
    }

    func fileExists(at url: URL) -> Bool {
        url.lastPathComponent == "sand-client-persistence"
    }

    func contentsOfDirectory(at url: URL) throws -> [URL] {
        if listingFails {
            throw CocoaError(.fileReadNoPermission)
        }
        return []
    }

    func modificationDate(of url: URL) -> Date? {
        nil
    }

    func resolvingSymlinks(in url: URL) -> URL {
        url
    }
}
