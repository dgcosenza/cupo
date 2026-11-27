import Foundation
import CupoCore

/// Reads the subscription name that the Grok CLI caches in `<home>/settings_cache.json`.
enum GrokBuildPlanReader {
    /// The plan name, or `nil` for any problem: a missing or unreadable file, malformed JSON, or an absent or blank name.
    /// A plan name is optional detail, so a failure here never fails the reading.
    static func planName(home: URL, files: any FileAccess) -> String? {
        let file = home.appendingPathComponent("settings_cache.json")
        guard let data = try? files.contents(of: file),
              let outer = try? JSONValue.parse(data),
              // The CLI stores its settings as a string that itself holds JSON, so the payload is parsed a second time.
              let payload = outer["payload"].stringValue,
              let settings = try? JSONValue.parse(payload),
              let name = settings["settings"]["subscription_tier_display"].stringValue else {
            return nil
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
