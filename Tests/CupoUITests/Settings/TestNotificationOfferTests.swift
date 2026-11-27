import Testing
@testable import CupoUI

@Suite("Send Test Notification is offered only where a delivery is allowed")
struct TestNotificationOfferTests {
    @Test("A live app that may notify offers the test")
    func liveAppAllowedOffersTheTest() {
        #expect(NotificationStatusLine.offersTestNotification(authorization: .allowed, isAllowedInCupo: true, isDemo: false))
    }

    @Test("Demo mode never offers the test, because the test would be a real notification about invented data")
    func demoModeNeverOffersTheTest() {
        #expect(NotificationStatusLine.offersTestNotification(authorization: .allowed, isAllowedInCupo: true, isDemo: true) == false)
    }

    @Test("Turning off Cupo’s own switch withdraws the test")
    func cupoSwitchOffWithdrawsTheTest() {
        #expect(NotificationStatusLine.offersTestNotification(authorization: .allowed, isAllowedInCupo: false, isDemo: false) == false)
    }

    @Test("Any permission macOS has not granted withdraws the test")
    func macOSRefusalWithdrawsTheTest() {
        for authorization in [NotificationAuthorization.denied, .notDetermined, .unavailable] {
            #expect(NotificationStatusLine.offersTestNotification(authorization: authorization, isAllowedInCupo: true,
                                                                  isDemo: false) == false)
        }
    }
}
