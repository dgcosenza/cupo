import Testing
@testable import CupoCore

@Suite struct ProviderErrorCaseNameTests {
    @Test func everyCaseReportsItsCaseName() {
        #expect(ProviderError.notInstalled("x").caseName == "notInstalled")
        #expect(ProviderError.needsAuthentication("x").caseName == "needsAuthentication")
        #expect(ProviderError.unavailable("x").caseName == "unavailable")
        #expect(ProviderError.rateLimited(retryAfter: 5).caseName == "rateLimited")
        #expect(ProviderError.network("x").caseName == "network")
        #expect(ProviderError.invalidResponse("x").caseName == "invalidResponse")
    }

    @Test func caseNameNeverContainsTheAssociatedMessage() {
        let secret = "sk-fake-secret-value"
        let cases: [ProviderError] = [
            .notInstalled(secret),
            .needsAuthentication(secret),
            .unavailable(secret),
            .network(secret),
            .invalidResponse(secret),
        ]
        for error in cases {
            #expect(!error.caseName.contains(secret))
        }
    }
}
