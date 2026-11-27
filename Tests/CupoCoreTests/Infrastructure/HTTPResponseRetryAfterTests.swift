import Foundation
import Testing
@testable import CupoCore

@Suite struct HTTPResponseRetryAfterTests {
    @Test func parsesDeltaSeconds() {
        let response = HTTPResponse(status: 429, headers: ["retry-after": "120"])
        #expect(response.retryAfter == 120)
        #expect(response.retryAfter(relativeTo: Date(timeIntervalSince1970: 0)) == 120)
    }

    @Test func parsesHTTPDateRelativeToNow() {
        let now = Date(timeIntervalSince1970: 784_111_777 - 120)
        let response = HTTPResponse(status: 503, headers: ["retry-after": "Sun, 06 Nov 1994 08:49:37 GMT"])
        #expect(HTTPResponse.date(fromRetryAfter: "Sun, 06 Nov 1994 08:49:37 GMT") == Date(timeIntervalSince1970: 784_111_777))
        #expect(response.retryAfter(relativeTo: now) == 120)
    }

    @Test func clampsPastHTTPDateToZero() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let response = HTTPResponse(status: 503, headers: ["retry-after": "Sun, 06 Nov 1994 08:49:37 GMT"])
        #expect(response.retryAfter(relativeTo: now) == 0)
    }

    @Test func rejectsInvalidValues() {
        let now = Date(timeIntervalSince1970: 0)
        #expect(HTTPResponse(status: 429, headers: ["retry-after": "bogus"]).retryAfter(relativeTo: now) == nil)
        #expect(HTTPResponse(status: 429, headers: ["retry-after": "-5"]).retryAfter(relativeTo: now) == nil)
        #expect(HTTPResponse(status: 429, headers: ["retry-after": "nan"]).retryAfter(relativeTo: now) == nil)
    }
}
