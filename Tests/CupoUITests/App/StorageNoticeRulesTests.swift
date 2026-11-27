import Testing
@testable import CupoUI

@Suite("Storage notice on the Overview")
struct StorageNoticeRulesTests {
    @Test("A current storage message is shown when nothing was dismissed")
    func shownWhenNotDismissed() {
        #expect(StorageNoticeRules.visibleMessage(current: "Two saved agents could not be read.", dismissed: nil)
            == "Two saved agents could not be read.")
    }

    @Test("A dismissed message stays hidden for as long as it does not change")
    func dismissedStaysHidden() {
        #expect(StorageNoticeRules.visibleMessage(current: "Two saved agents could not be read.",
                                                  dismissed: "Two saved agents could not be read.") == nil)
    }

    @Test("A changed message is shown again after a dismissal of the earlier one")
    func changedMessageReturns() {
        #expect(StorageNoticeRules.visibleMessage(current: "The usage history could not be saved.",
                                                  dismissed: "Two saved agents could not be read.")
            == "The usage history could not be saved.")
    }

    @Test("Without a message, or with an empty one, nothing is shown")
    func nothingWithoutAMessage() {
        #expect(StorageNoticeRules.visibleMessage(current: nil, dismissed: nil) == nil)
        #expect(StorageNoticeRules.visibleMessage(current: "", dismissed: nil) == nil)
    }
}
