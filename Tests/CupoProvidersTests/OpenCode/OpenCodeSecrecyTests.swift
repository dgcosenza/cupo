import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The OpenRouter key never leaves the request: not in a fact, a window, a note, an error, a tool argument or a host.
@Suite struct OpenCodeSecrecyTests {
    /// The key that every keys file of these tests holds.
    private let key = "FAKE-OPENROUTER-KEY"

    /// A rig with the database, the fixture keys file and the given key answer.
    private func makeRig(status: Int, json: String) -> OpenCodeRig {
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.answerQueries(OpenCodeFixtures.usageRow)
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.answerKey(status: status, json: json)
        return rig
    }

    @Test func theKeyAppearsInNoReadingForAnyAnswer() async throws {
        let answers: [(status: Int, json: String)] = [
            (200, OpenCodeFixtures.freeTierKey),
            (200, OpenCodeFixtures.budgetKey),
            (401, "{\"error\":\"FAKE-OPENROUTER-KEY\"}"),
            (403, "{}"),
            (500, "{\"echo\":\"FAKE-OPENROUTER-KEY\"}"),
            (200, "not json FAKE-OPENROUTER-KEY"),
        ]
        for answer in answers {
            let reading = try await makeRig(status: answer.status, json: answer.json).reading(for: OpenCodeRig.account())
            let text = String(describing: reading)
            #expect(!text.contains(key), "HTTP \(answer.status)")
        }
    }

    @Test func theKeyAppearsInNoErrorForAnyFailure() async {
        let rig = OpenCodeRig()
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        // The database is missing, so the reading fails before the key is used.
        let error = await rig.providerError(for: OpenCodeRig.account())
        let message = error?.message ?? ""
        #expect(!message.contains(key))
        #expect(rig.runs.runs.isEmpty)
    }

    @Test func theKeyIsNotPassedToTheTool() async throws {
        let rig = makeRig(status: 200, json: OpenCodeFixtures.freeTierKey)
        _ = try await rig.reading(for: OpenCodeRig.account())
        for run in rig.runs.runs {
            #expect(!run.arguments.joined(separator: " ").contains(key))
        }
    }

    @Test func theKeyIsNotInAnyFailureMessageOfTheKeyRequest() async throws {
        // The transport's own message repeats the key; the reading must not carry it into any fact or window.
        let rig = OpenCodeRig()
        rig.addDatabase()
        rig.answerQueries(OpenCodeFixtures.usageRow)
        rig.write(OpenCodeFixtures.keysEnv, at: OpenCodeRig.keysFile)
        rig.parts.http.on("GET", urlContaining: "openrouter.ai/api/v1/key") { _ in
            throw ProviderError.network("Bearer FAKE-OPENROUTER-KEY could not be sent.")
        }
        let reading = try await rig.reading(for: OpenCodeRig.account())
        #expect(reading.facts.last == UsageFact(label: "OpenRouter", value: "Not reachable right now."))
        #expect(!String(describing: reading).contains(key))
    }

    @Test func theKeyStaysOutOfTheRequestUrl() async throws {
        let rig = makeRig(status: 200, json: OpenCodeFixtures.freeTierKey)
        _ = try await rig.reading(for: OpenCodeRig.account())
        for request in rig.parts.http.requests {
            #expect(!request.url.absoluteString.contains(key))
        }
    }
}
