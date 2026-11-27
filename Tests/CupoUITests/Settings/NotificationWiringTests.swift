import Testing
import CupoCore
import CupoTestSupport
@testable import CupoUI

@MainActor
@Suite("Notification wiring")
struct NotificationWiringTests {
    private func makeModel(isDemo: Bool) -> AppModel {
        AppModel(
            registry: ProviderRegistry([]),
            storage: InMemoryAppStorage(),
            environment: TestEnvironment.make().environment,
            isDemo: isDemo
        )
    }

    @Test("A demo model gets no notification handler, so its invented readings never reach the notification centre")
    func demoModelIsNotConnected() {
        let model = makeModel(isDemo: true)
        NotificationWiring.connect(model)
        #expect(model.notificationHandler == nil)
    }

    @Test("A live model is connected to the notification service")
    func liveModelIsConnected() {
        let model = makeModel(isDemo: false)
        NotificationWiring.connect(model)
        #expect(model.notificationHandler != nil)
    }
}
