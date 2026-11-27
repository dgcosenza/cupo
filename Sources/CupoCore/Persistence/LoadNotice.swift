import Foundation

/// The sentences that tell the user about saved data left out while loading (see `AppStorage.consumeLoadNotices`).
/// Each case is one complete sentence, so no sentence is ever assembled from fragments.
enum LoadNotice {
    /// Entries of a list or map that could not be read and were left out.
    enum Skipped {
        case agents(count: Int)
        case usageReadings(count: Int)
        case usageSamples(count: Int)
    }

    /// A whole document that could not be read and was moved aside.
    enum Moved {
        case agents
        case usageReadings
        case usageHistory
        case settings
        case notificationHistory
    }

    /// The sentence for entries left out of a list. `keptCopy` is `false` in a folder Cupo only reads, where no copy
    /// of the file is kept, so the sentence does not claim one.
    static func sentence(skipped kind: Skipped, keptCopy: Bool = true) -> String {
        guard keptCopy else {
            return sentenceWithoutCopy(skipped: kind)
        }
        switch kind {
        case .agents(let count):
            if count == 1 {
                return String(localized: "1 saved agent could not be read and was left out. A copy of the original file was kept in Cupo’s data folder.")
            }
            return String(localized: "\(count) saved agents could not be read and were left out. A copy of the original file was kept in Cupo’s data folder.")
        case .usageReadings(let count):
            if count == 1 {
                return String(localized: "1 saved usage reading could not be read and was left out. A copy of the original file was kept in Cupo’s data folder.")
            }
            return String(localized: "\(count) saved usage readings could not be read and were left out. A copy of the original file was kept in Cupo’s data folder.")
        case .usageSamples(let count):
            if count == 1 {
                return String(localized: "1 usage sample of an agent could not be read and was left out. A copy of the original file was kept in Cupo’s data folder.")
            }
            return String(localized: "\(count) usage samples of an agent could not be read and were left out. A copy of the original file was kept in Cupo’s data folder.")
        }
    }

    /// The entries sentences for a folder where no copy is kept.
    private static func sentenceWithoutCopy(skipped kind: Skipped) -> String {
        switch kind {
        case .agents(let count):
            if count == 1 {
                return String(localized: "1 saved agent could not be read and was left out.")
            }
            return String(localized: "\(count) saved agents could not be read and were left out.")
        case .usageReadings(let count):
            if count == 1 {
                return String(localized: "1 saved usage reading could not be read and was left out.")
            }
            return String(localized: "\(count) saved usage readings could not be read and were left out.")
        case .usageSamples(let count):
            if count == 1 {
                return String(localized: "1 usage sample of an agent could not be read and was left out.")
            }
            return String(localized: "\(count) usage samples of an agent could not be read and were left out.")
        }
    }

    static func sentence(moved kind: Moved) -> String {
        switch kind {
        case .agents:
            return String(localized: "Cupo could not read its saved agents, so the file was moved aside. A copy is kept in Cupo’s data folder.")
        case .usageReadings:
            return String(localized: "Cupo could not read its saved usage numbers, so the file was moved aside. A copy is kept in Cupo’s data folder.")
        case .usageHistory:
            return String(localized: "Cupo could not read the saved usage history of an agent, so the file was moved aside. A copy is kept in Cupo’s data folder.")
        case .settings:
            return String(localized: "Cupo could not read its saved settings, so the file was moved aside. A copy is kept in Cupo’s data folder.")
        case .notificationHistory:
            return String(localized: "Cupo could not read its notification history, so the file was moved aside. A copy is kept in Cupo’s data folder.")
        }
    }
}
