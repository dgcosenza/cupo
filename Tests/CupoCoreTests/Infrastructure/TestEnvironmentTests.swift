import Foundation
import Testing
import CupoCore
import CupoTestSupport

@Suite struct TestEnvironmentTests {
    @Test func referenceNowIsTheDocumentedInstant() {
        #expect(TestEnvironment.referenceNow == FlexibleDateParser.parse("2026-10-11T15:53:20Z"))
    }

    @Test func environmentReadsItsClockAtEachCall() {
        let parts = TestEnvironment.make()
        let environment = parts.environment
        #expect(environment.now() == TestEnvironment.referenceNow)

        parts.clock.advance(by: 90)
        #expect(environment.now() == TestEnvironment.referenceNow.addingTimeInterval(90))

        parts.clock.now = Date(timeIntervalSince1970: 0)
        #expect(environment.now() == Date(timeIntervalSince1970: 0))
    }

    @Test func environmentUsesTheHomeAndTheFakesOfThisTest() async throws {
        let parts = TestEnvironment.make(now: Date(timeIntervalSince1970: 500))
        let environment = parts.environment
        #expect(environment.homeDirectory == TestEnvironment.home)
        #expect(environment.now() == Date(timeIntervalSince1970: 500))

        let file = TestEnvironment.home.appendingPathComponent("x.txt")
        parts.files.setFile(file, "x")
        let observed1 = try environment.files.contents(of: file)
        #expect(observed1 == Data("x".utf8))

        parts.http.on(urlContaining: "/ping", status: 204, json: "")
        let response = try await environment.http.send(HTTPRequest(url: URL(string: "https://api.example.test/ping")!))
        #expect(response.status == 204)
    }

    @Test func clockMovesBackwardsForNegativeValues() {
        let clock = TestClock(TestEnvironment.referenceNow)
        clock.advance(by: -60)
        #expect(clock.now == TestEnvironment.referenceNow.addingTimeInterval(-60))
    }

    @Test func separateMakeCallsGiveIndependentFakes() {
        let first = TestEnvironment.make()
        let second = TestEnvironment.make()
        let file = TestEnvironment.home.appendingPathComponent("only-in-first.txt")
        first.files.setFile(file, "x")
        first.clock.advance(by: 10)

        #expect(!second.files.fileExists(at: file))
        #expect(second.clock.now == TestEnvironment.referenceNow)
    }

    @Test func unroutedHTTPRequestsThroughTheEnvironmentFail() async {
        let environment = TestEnvironment.make().environment
        do {
            _ = try await environment.http.send(HTTPRequest(url: URL(string: "https://api.example.test/none")!))
            Issue.record("an unrouted request was answered")
        } catch let error as ProviderError {
            #expect(error == .network("No fake route for this request."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
