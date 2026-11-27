import Foundation
import Testing
import CupoCore
import CupoTestSupport

private let fakeBase = "https://api.example.test"

@Suite struct FakeHTTPClientTests {
    @Test func firstMatchingRouteAnswers() async throws {
        let http = FakeHTTPClient()
        http.on(urlContaining: "/usage", status: 200, json: #"{"first":true}"#)
        http.on(urlContaining: "/usage", status: 500, json: #"{"second":true}"#)
        let response = try await http.send(HTTPRequest(url: URL(string: "\(fakeBase)/usage")!))
        #expect(response.status == 200)
        #expect(response.body == Data(#"{"first":true}"#.utf8))
    }

    @Test func fragmentMatchesAnywhereInTheURLIncludingTheQuery() async throws {
        let http = FakeHTTPClient()
        http.on(urlContaining: "limit=5", status: 200, json: "{}")
        let response = try await http.send(HTTPRequest(url: URL(string: "\(fakeBase)/list?limit=5")!))
        #expect(response.status == 200)
    }

    @Test func methodFilterSkipsRoutesForOtherMethods() async throws {
        let http = FakeHTTPClient()
        http.on("POST", urlContaining: "/token", status: 201, json: "{}")
        http.on(urlContaining: "/token", status: 200, json: "{}")
        let get = try await http.send(HTTPRequest(method: "GET", url: URL(string: "\(fakeBase)/token")!))
        let post = try await http.send(HTTPRequest(method: "POST", url: URL(string: "\(fakeBase)/token")!))
        #expect(get.status == 200)
        #expect(post.status == 201)
    }

    @Test func methodMatchingIgnoresCase() async throws {
        let http = FakeHTTPClient()
        http.on("post", urlContaining: "/token", status: 201, json: "{}")
        let response = try await http.send(HTTPRequest(method: "POST", url: URL(string: "\(fakeBase)/token")!))
        #expect(response.status == 201)
    }

    @Test func unmatchedRequestThrowsNetworkErrorAndIsStillRecorded() async {
        let http = FakeHTTPClient()
        http.on(urlContaining: "/known", status: 200, json: "{}")
        do {
            _ = try await http.send(HTTPRequest(url: URL(string: "\(fakeBase)/unknown")!))
            Issue.record("an unmatched request was answered")
        } catch let error as ProviderError {
            #expect(error == .network("No fake route for this request."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(http.requests.map(\.url.path) == ["/unknown"])
    }

    @Test func everyRequestIsRecordedInOrder() async throws {
        let http = FakeHTTPClient()
        http.on(urlContaining: "/a", status: 200, json: "{}")
        http.on(urlContaining: "/b", status: 200, json: "{}")
        _ = try await http.send(HTTPRequest(url: URL(string: "\(fakeBase)/a")!))
        _ = try await http.send(HTTPRequest(url: URL(string: "\(fakeBase)/b")!))
        #expect(http.requests.map(\.url.path) == ["/a", "/b"])
    }

    @Test func jsonRouteLowerCasesHeaderNamesAndKeepsTheBody() async throws {
        let http = FakeHTTPClient()
        http.on(urlContaining: "/limited", status: 429, json: #"{"error":"slow"}"#, headers: ["Retry-After": "12"])
        let response = try await http.send(HTTPRequest(url: URL(string: "\(fakeBase)/limited")!))
        #expect(response.status == 429)
        #expect(response.headers == ["retry-after": "12"])
        #expect(response.retryAfter == 12)
        #expect(response.body == Data(#"{"error":"slow"}"#.utf8))
    }

    @Test func respondHandlerSeesTheRequestAndItsErrorsPropagate() async throws {
        let http = FakeHTTPClient()
        http.on(urlContaining: "/echo") { request in
            HTTPResponse(status: 200, body: request.body ?? Data())
        }
        http.on(urlContaining: "/fail") { _ in
            throw ProviderError.needsAuthentication("Sign in again.")
        }
        let echoed = try await http.send(HTTPRequest(method: "POST", url: URL(string: "\(fakeBase)/echo")!, body: Data("ping".utf8)))
        #expect(echoed.body == Data("ping".utf8))
        do {
            _ = try await http.send(HTTPRequest(url: URL(string: "\(fakeBase)/fail")!))
            Issue.record("the failing route answered")
        } catch let error as ProviderError {
            #expect(error == .needsAuthentication("Sign in again."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func concurrentSendsAreAllRecordedAndAnswered() async throws {
        let http = FakeHTTPClient()
        http.on(urlContaining: "/many", status: 200, json: "{}")
        try await withThrowingTaskGroup(of: Int.self) { group in
            for index in 0..<50 {
                group.addTask {
                    try await http.send(HTTPRequest(url: URL(string: "\(fakeBase)/many?i=\(index)")!)).status
                }
            }
            var statuses: [Int] = []
            for try await status in group {
                statuses.append(status)
            }
            #expect(statuses.count == 50)
            #expect(statuses.allSatisfy { $0 == 200 })
        }
        #expect(http.requests.count == 50)
    }
}
