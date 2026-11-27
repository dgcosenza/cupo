import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The plan name read from `settings_cache.json`. Every problem gives `nil`, and none is an error.
@Suite struct GrokBuildPlanReaderTests {
    private let file = GrokBuildRig.home.appendingPathComponent("settings_cache.json")

    /// The plan name for a settings file with `contents`, or for no file when `contents` is `nil`.
    private func planName(for contents: String?) -> String? {
        let files = InMemoryFileAccess()
        if let contents {
            files.setFile(file, contents)
        }
        return GrokBuildPlanReader.planName(home: GrokBuildRig.home, files: files)
    }

    /// A settings file whose `payload` is the string form of `inner`, as the CLI writes it.
    private func cache(inner: String) -> String {
        let escaped = inner
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return #"{"payload":"\#(escaped)","signature":[2,226,218,73]}"#
    }

    /// The inner settings document with the given display name.
    private func settings(display: String) -> String {
        #"{"settings":{"subscription_tier":null,"subscription_tier_display":\#(display)}}"#
    }

    @Test func theFixtureGivesTheDisplayedTier() {
        #expect(planName(for: GrokBuildFixtures.settingsCache) == "SuperGrok")
    }

    @Test func aMissingFileGivesNoPlan() {
        #expect(planName(for: nil) == nil)
    }

    @Test func aFileThatIsNotJSONGivesNoPlan() {
        #expect(planName(for: "{") == nil)
        #expect(planName(for: "") == nil)
    }

    @Test func aMissingPayloadGivesNoPlan() {
        #expect(planName(for: #"{"signature":[1]}"#) == nil)
    }

    @Test func aPayloadThatIsAnObjectInsteadOfAStringGivesNoPlan() {
        #expect(planName(for: #"{"payload":{"settings":{"subscription_tier_display":"SuperGrok"}}}"#) == nil)
    }

    @Test func aPayloadThatIsNotJSONGivesNoPlan() {
        #expect(planName(for: #"{"payload":"not json"}"#) == nil)
    }

    @Test func aMissingSettingsObjectGivesNoPlan() {
        #expect(planName(for: cache(inner: #"{"fetched_at":"2026-10-11T07:22:47Z"}"#)) == nil)
    }

    @Test func aMissingDisplayNameGivesNoPlan() {
        #expect(planName(for: cache(inner: #"{"settings":{"subscription_tier":null}}"#)) == nil)
    }

    @Test func aNullDisplayNameGivesNoPlan() {
        #expect(planName(for: cache(inner: settings(display: "null"))) == nil)
    }

    @Test func aDisplayNameThatIsNotAStringGivesNoPlan() {
        #expect(planName(for: cache(inner: settings(display: "7"))) == nil)
    }

    @Test func aBlankDisplayNameGivesNoPlan() {
        #expect(planName(for: cache(inner: settings(display: #""   ""#))) == nil)
    }

    @Test func aDisplayNameIsTrimmed() {
        #expect(planName(for: cache(inner: settings(display: #"" SuperGrok Heavy ""#))) == "SuperGrok Heavy")
    }

    @Test func aPlanWithAnotherNameIsReadAsItIs() {
        #expect(planName(for: cache(inner: settings(display: #""Free""#))) == "Free")
    }
}
