import Foundation

/// The sentences Cupo shows for Grok Bot. Each is built with `String(localized:)`, so a translation is found by the sentence itself.
enum GrokBotMessages {
    /// Failure: the app’s cache folder is missing, so Grok Bot has not stored anything on this Mac.
    static let notInstalled = String(localized: "Grok Bot has not stored any data on this Mac.")
    /// Failure: the folder holds no weekly-usage entry, or the app has not recorded a reading yet.
    static let noReading = String(localized: "Grok Bot has not recorded a usage reading yet. Open Grok Bot once.")
    /// Failure: the cache exists but cannot be listed, read or decoded, or it has no usage percentage.
    static let unreadable = String(localized: "Grok Bot’s usage cache could not be read.")
    /// Detection summary: the cache folder exists. Its contents are not checked.
    static let detected = String(localized: "Grok Bot’s usage cache folder is present on this Mac.")
}
