import Testing
import UserNotifications
@testable import CupoUI

@Suite("Notification permission")
struct NotificationAuthorizationTests {
    @Test("The system’s authorized and provisional statuses allow notifications")
    func allowedStatuses() {
        #expect(NotificationAuthorization(.authorized) == .allowed)
        #expect(NotificationAuthorization(.provisional) == .allowed)
    }

    @Test("A refused permission is denied, and an unanswered one is not determined")
    func refusedAndUnanswered() {
        #expect(NotificationAuthorization(.denied) == .denied)
        #expect(NotificationAuthorization(.notDetermined) == .notDetermined)
    }

    @Test("A refused permission is explained with an action while Cupo’s own switch is on")
    func deniedExplained() {
        let line = NotificationStatusLine.make(authorization: .denied, isAllowedInCupo: true)
        #expect(line?.text == "Notifications for Cupo are turned off in System Settings.")
        #expect(line?.needsAttention == true)
        #expect(line?.action == .openSystemSettings)
    }

    @Test("A refused permission is not explained while Cupo’s own switch is off")
    func deniedIgnoredWhenOff() {
        #expect(NotificationStatusLine.make(authorization: .denied, isAllowedInCupo: false) == nil)
    }

    @Test("An install-only feature says it is available when Cupo runs as an installed app, whatever the switch")
    func unavailableExplained() {
        for allowed in [true, false] {
            let line = NotificationStatusLine.make(authorization: .unavailable, isAllowedInCupo: allowed)
            #expect(line?.text == "Notifications are available when Cupo runs as an installed app.")
            #expect(line?.needsAttention == false)
            #expect(line?.action == nil)
        }
    }

    @Test("Nothing is explained when notifications are allowed")
    func nothingToExplain() {
        #expect(NotificationStatusLine.make(authorization: .allowed, isAllowedInCupo: true) == nil)
    }

    @Test("A permission macOS has not asked for is explained with an action while Cupo’s own switch is on")
    func notDeterminedExplained() {
        let line = NotificationStatusLine.make(authorization: .notDetermined, isAllowedInCupo: true)
        #expect(line?.text == "macOS has not asked for permission to show notifications yet.")
        #expect(line?.needsAttention == false)
        #expect(line?.action == .requestPermission)
    }

    @Test("An unasked permission is not explained while Cupo’s own switch is off")
    func notDeterminedIgnoredWhenOff() {
        #expect(NotificationStatusLine.make(authorization: .notDetermined, isAllowedInCupo: false) == nil)
    }
}
