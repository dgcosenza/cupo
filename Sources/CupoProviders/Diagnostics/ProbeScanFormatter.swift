import Foundation
import CupoCore

/// Renders the `--scan` report as the text report or as one JSON object.
///
/// Every function here is pure: it reads no system state and prints nothing. An entry holds only a detection sentence,
/// so no token and no account can reach the output.
enum ProbeScanFormatter {
    /// The heading of the provider kinds, in the text report. The same heading as in `cupo scan`.
    static let automaticHeading = "Read automatically"
    /// The heading of the templates, in the text report. The same heading as in `cupo scan`.
    static let byHandHeading = "Tracked by hand"
    /// The line under the second heading when no template was found.
    static let noTemplateLine = "No agent tracked by hand was found on this Mac."

    /// The text report: the two groups, each under its heading, with one block per entry and a blank line between blocks.
    static func text(_ report: ProbeScanReport) -> String {
        let automatic = report.readAutomatically.map { entry in
            block(name: entry.name, identifier: entry.kind.rawValue, detection: entry.detection)
        }
        let byHand = report.trackedByHand.map { template in
            block(name: template.name, identifier: template.id, detection: template.detection)
        }
        let handBody = byHand.isEmpty ? noTemplateLine : byHand.joined(separator: "\n\n")
        let text = [
            automaticHeading,
            "",
            automatic.joined(separator: "\n\n"),
            "",
            byHandHeading,
            "",
            handBody,
        ].joined(separator: "\n") + "\n"
        // A detection sentence is supplied by a provider, so the finished report gets the same final filter as the probe.
        return SecretRedactor.redact(text)
    }

    /// The JSON report: one object with the two groups, `readAutomatically` and `trackedByHand`, each an array of objects.
    /// A provider object has a `kind` and a `null` `template`; a template object has the reverse. Both have the same other keys.
    static func json(_ report: ProbeScanReport) -> String {
        let object: [String: Any] = [
            "readAutomatically": report.readAutomatically.map(providerObject),
            "trackedByHand": report.trackedByHand.map(templateObject),
        ]
        // Every value is a string, a boolean or null, so serialization cannot fail; the fallback keeps the output a valid JSON object.
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]))
            ?? Data("{}".utf8)
        return SecretRedactor.redact(String(decoding: data, as: UTF8.self) + "\n")
    }

    /// One block of the text report: the name with its identifier, then whether it was detected and why.
    private static func block(name: String, identifier: String, detection: DetectionResult) -> String {
        let verdict = detection.isDetected ? "yes" : "no"
        return "\(name) (\(identifier))\n  Detected: \(verdict). \(detection.summary)"
    }

    private static func providerObject(_ entry: ProbeScanEntry) -> [String: Any] {
        [
            "kind": entry.kind.rawValue,
            "template": NSNull(),
            "name": entry.name,
            "detected": entry.detection.isDetected,
            "detection": entry.detection.summary,
        ]
    }

    private static func templateObject(_ template: ProbeScanTemplate) -> [String: Any] {
        [
            "kind": NSNull(),
            "template": template.id,
            "name": template.name,
            "detected": template.detection.isDetected,
            "detection": template.detection.summary,
        ]
    }
}
