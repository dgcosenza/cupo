import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Selecting the sign-in entry of `auth.json`, the expiry rule and the file-level failures.
@Suite struct GrokBuildCredentialsTests {
    private let now = TestEnvironment.referenceNow

    /// The session that `selectSession` chooses from a document written as JSON text.
    private func selected(_ document: String) throws -> GrokBuildSession? {
        let root = try JSONValue.parse(document)
        return GrokBuildCredentials.selectSession(from: root)
    }

    // MARK: Choosing the entry

    @Test func theEntryWithTheLatestExpiryIsChosen() throws {
        let session = try selected("""
        {"a::1":{"key":"KEY-A","expires_at":"2026-10-11T21:00:00Z"},
         "b::2":{"key":"KEY-B","expires_at":"2026-10-12T09:00:00Z"},
         "c::3":{"key":"KEY-C","expires_at":"2026-10-11T23:00:00Z"}}
        """)
        #expect(session?.key == "KEY-B")
    }

    @Test func aDatedEntryIsChosenBeforeAnUndatedOneEvenWhenTheUndatedNameSortsFirst() throws {
        let session = try selected(#"{"a::1":{"key":"KEY-A"},"b::2":{"key":"KEY-B","expires_at":"2026-10-11T21:00:00Z"}}"#)
        #expect(session?.key == "KEY-B")
    }

    @Test func whenNoEntryHasAnExpiryTheFirstNameWins() throws {
        let session = try selected(#"{"z::9":{"key":"KEY-Z"},"a::1":{"key":"KEY-A"}}"#)
        #expect(session?.key == "KEY-A")
    }

    @Test func aTieKeepsTheEntryWhoseNameSortsFirst() throws {
        let session = try selected(#"{"z::9":{"key":"KEY-Z","expires_at":"2026-10-12T09:00:00Z"},"m::5":{"key":"KEY-M","expires_at":"2026-10-12T09:00:00Z"}}"#)
        #expect(session?.key == "KEY-M")
    }

    @Test func entriesWithoutAKeyAreIgnored() throws {
        let session = try selected(#"{"a::1":{"expires_at":"2026-10-12T09:00:00Z"},"b::2":{"key":""},"c::3":{"key":"KEY-C","expires_at":"2026-10-11T21:00:00Z"}}"#)
        #expect(session?.key == "KEY-C")
    }

    @Test func entriesThatAreNotObjectsAreIgnored() throws {
        let session = try selected(#"{"a::1":"KEY-A","b::2":["KEY-B"],"c::3":{"key":"KEY-C"}}"#)
        #expect(session?.key == "KEY-C")
    }

    @Test func aKeyThatIsNotAStringIsIgnoredAndAnExpiryThatIsNotADateIsNoExpiry() throws {
        let session = try selected(#"{"a::1":{"key":42,"expires_at":"2026-10-12T09:00:00Z"},"b::2":{"key":null},"c::3":{"key":"KEY-C","expires_at":true}}"#)
        #expect(session?.key == "KEY-C")
        #expect(session?.expiresAt == nil)
    }

    @Test func aDocumentWithoutAUsableEntryHasNoSession() throws {
        let empty = try selected("{}")
        let blankKey = try selected(#"{"a::1":{"key":""}}"#)
        let array = try selected("[]")
        let string = try selected(#""KEY-A""#)
        #expect(empty == nil)
        #expect(blankKey == nil)
        #expect(array == nil)
        #expect(string == nil)
    }

    @Test func theEmailIsTheAccountLabelAndAnEmptyEmailIsNoLabel() throws {
        let labelled = try selected(#"{"a::1":{"key":"K","email":"person@example.com"}}"#)
        let blank = try selected(#"{"a::1":{"key":"K","email":""}}"#)
        #expect(labelled?.email == "person@example.com")
        #expect(blank?.email == nil)
    }

    @Test func anExpiryMayBeGivenAsUnixSecondsOrMilliseconds() throws {
        let seconds = try selected(#"{"a::1":{"key":"K","expires_at":1791795600}}"#)
        let millis = try selected(#"{"a::1":{"key":"K","expires_at":1791795600000}}"#)
        #expect(GrokBuildRig.sameInstant(seconds?.expiresAt, Date(timeIntervalSince1970: 1_791_795_600)))
        #expect(GrokBuildRig.sameInstant(millis?.expiresAt, Date(timeIntervalSince1970: 1_791_795_600)))
    }

    // MARK: The expiry rule

    @Test func aSessionExpiringWithinSixtySecondsIsExpired() {
        let atSixty = GrokBuildSession(key: "K", expiresAt: now.addingTimeInterval(60), email: nil)
        let atFiftyNine = GrokBuildSession(key: "K", expiresAt: now.addingTimeInterval(59), email: nil)
        #expect(GrokBuildCredentials.isExpired(atSixty, at: now))
        #expect(GrokBuildCredentials.isExpired(atFiftyNine, at: now))
    }

    @Test func aSessionOutlastingSixtySecondsIsNotExpired() {
        let atSixtyOne = GrokBuildSession(key: "K", expiresAt: now.addingTimeInterval(61), email: nil)
        #expect(!GrokBuildCredentials.isExpired(atSixtyOne, at: now))
    }

    @Test func aSessionThatAlreadyEndedIsExpired() {
        let past = GrokBuildSession(key: "K", expiresAt: now.addingTimeInterval(-1), email: nil)
        #expect(GrokBuildCredentials.isExpired(past, at: now))
    }

    @Test func aSessionWithoutAnExpiryIsNotTreatedAsExpired() {
        let undated = GrokBuildSession(key: "K", expiresAt: nil, email: nil)
        #expect(!GrokBuildCredentials.isExpired(undated, at: now))
    }

    // MARK: The file

    @Test func aMissingFileIsNotInstalled() throws {
        let rig = GrokBuildRig()
        #expect(throws: ProviderError.notInstalled("Grok Build is not signed in on this Mac.")) {
            try GrokBuildCredentials.readSession(home: GrokBuildRig.home, in: rig.environment)
        }
    }

    @Test func anEmptyFileIsUnreadable() throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", "")
        #expect(throws: ProviderError.invalidResponse("Grok Build sent a response Cupo could not read.")) {
            try GrokBuildCredentials.readSession(home: GrokBuildRig.home, in: rig.environment)
        }
    }

    @Test func aMalformedFileIsUnreadable() throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", #"{"https://auth.x.ai::1": {"key": "FAKE-GROK-SESSION-KEY""#)
        #expect(throws: ProviderError.invalidResponse("Grok Build sent a response Cupo could not read.")) {
            try GrokBuildCredentials.readSession(home: GrokBuildRig.home, in: rig.environment)
        }
    }

    @Test func aFileThatIsNotAJSONObjectIsUnreadable() throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", #"["FAKE-GROK-SESSION-KEY"]"#)
        #expect(throws: ProviderError.invalidResponse("Grok Build sent a response Cupo could not read.")) {
            try GrokBuildCredentials.readSession(home: GrokBuildRig.home, in: rig.environment)
        }
    }

    @Test func aFileThatCannotBeReadIsUnreadable() throws {
        // A directory where the file should be exists, but its contents cannot be read as a file.
        let rig = GrokBuildRig()
        rig.write("auth.json/inner.txt", "x")
        #expect(throws: ProviderError.invalidResponse("Grok Build sent a response Cupo could not read.")) {
            try GrokBuildCredentials.readSession(home: GrokBuildRig.home, in: rig.environment)
        }
    }

    @Test func aFileWithoutUsableEntriesIsSignedOut() throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", "{}")
        #expect(throws: ProviderError.needsAuthentication("Grok Build is signed out. Run `grok login`.")) {
            try GrokBuildCredentials.readSession(home: GrokBuildRig.home, in: rig.environment)
        }
    }

    @Test func theFixtureFileGivesTheFixtureSession() throws {
        let rig = GrokBuildRig()
        rig.write("auth.json", GrokBuildFixtures.auth)
        let session = try GrokBuildCredentials.readSession(home: GrokBuildRig.home, in: rig.environment)
        #expect(session.key == GrokBuildFixtures.sessionKey)
        #expect(session.email == "person@example.com")
        #expect(GrokBuildRig.sameInstant(session.expiresAt, Date(timeIntervalSince1970: 1_791_755_673.889800)))
    }

    // MARK: Secrecy of the value

    @Test func aSessionDescribesItselfWithoutItsKey() {
        let session = GrokBuildSession(key: GrokBuildFixtures.sessionKey, expiresAt: nil, email: "person@example.com")
        #expect(!String(describing: session).contains(GrokBuildFixtures.sessionKey))
        #expect(!String(reflecting: session).contains(GrokBuildFixtures.sessionKey))
        #expect(String(describing: session) == "GrokBuildSession(key: <redacted>)")
    }
}
