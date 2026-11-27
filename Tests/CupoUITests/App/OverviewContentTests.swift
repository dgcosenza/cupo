import Testing
@testable import CupoUI

@Suite("Overview content while the model loads")
struct OverviewContentTests {
    @Test("Until the model has loaded it is loading, whatever the agent count, so no empty state flashes")
    func loadingBeforeTheModelHasLoaded() {
        #expect(OverviewContent.make(hasLoaded: false, accountCount: 0) == .loading)
        #expect(OverviewContent.make(hasLoaded: false, accountCount: 3) == .loading)
    }

    @Test("Once loaded, no agents is the empty state")
    func emptyAfterLoading() {
        #expect(OverviewContent.make(hasLoaded: true, accountCount: 0) == .empty)
    }

    @Test("Once loaded, any agent shows the agents")
    func agentsAfterLoading() {
        #expect(OverviewContent.make(hasLoaded: true, accountCount: 1) == .agents)
        #expect(OverviewContent.make(hasLoaded: true, accountCount: 6) == .agents)
    }
}
