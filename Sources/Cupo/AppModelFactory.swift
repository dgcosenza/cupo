import Foundation
import CupoCore
import CupoProviders
import CupoUI

/// Builds the model for one launch: demo mode on synthetic data held in memory, or the live providers on the user’s
/// saved data.
@MainActor
enum AppModelFactory {
    /// The model for `options`. Demo mode never reads or writes a file and never uses a live provider.
    static func makeModel(for options: LaunchOptions) -> AppModel {
        if options.isDemo {
            return makeDemoModel(showsWelcome: options.route == .welcome)
        }
        let directory = options.dataDirectory ?? FileAppStorage.defaultDirectory()
        return AppModel(
            registry: LiveProviders.registry(),
            storage: FileAppStorage(directory: directory),
            environment: .live(),
            tokenLogs: LiveProviders.tokenLogs()
        )
    }

    /// Demo accounts with their history and the readings they start with, held in memory. Onboarding counts as finished
    /// unless the welcome sheet was asked for.
    private static func makeDemoModel(showsWelcome: Bool) -> AppModel {
        let now = Date()
        var settings = AppSettings()
        settings.hasCompletedOnboarding = !showsWelcome
        let storage = InMemoryAppStorage(accounts: DemoData.accounts(now: now), settings: settings)
        for (accountID, points) in DemoData.history(now: now) {
            _ = try? storage.appendHistory(points, accountID: accountID)
        }
        _ = try? storage.saveSnapshots(DemoData.snapshots(now: now))
        return AppModel(
            registry: DemoData.registry(),
            storage: storage,
            environment: DemoEnvironment.make(),
            isDemo: true
        )
    }
}
