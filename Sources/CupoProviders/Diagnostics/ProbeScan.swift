import Foundation
import CupoCore

/// One provider kind as `--scan` lists it: its name and what the offline check found on this Mac.
struct ProbeScanEntry: Sendable, Equatable {
    /// The provider kind that was checked.
    let kind: ProviderKind
    /// The display name from the catalog.
    let name: String
    /// What the offline check found, with the sentence that says why.
    let detection: DetectionResult
}

/// One agent template that `--scan` found on this Mac (E4.1, P11.2): its identifier, its name and the sentence that says what was found.
struct ProbeScanTemplate: Sendable, Equatable {
    /// The template identifier, such as `cursor`.
    let id: String
    /// The display name from the catalog, such as "Cursor".
    let name: String
    /// What the existence checks found, with the sentence that says so. Always detected: only found templates are listed.
    let detection: DetectionResult
}

/// What `--scan` lists: the provider kinds that are read automatically, and the templates tracked by hand that were found.
struct ProbeScanReport: Sendable, Equatable {
    /// Every provider kind except `manual`, detected or not, in the order of `ProviderKind`.
    let readAutomatically: [ProbeScanEntry]
    /// The templates of the catalog that were found on this Mac, in catalog order. A template that was not found is not listed.
    let trackedByHand: [ProbeScanTemplate]
}

/// What discovery finds on this Mac, listed without checking any usage and without adding any account.
enum ProbeScan {
    /// The detection of every provider kind that discovery offers, and of every template that is found. `manual` is never
    /// discovered, so it is left out. A provider is asked whether it is detected and never for a reading; a template is checked
    /// by existence only (`TemplateDetector`). A kind without a registered provider is reported as not detected, the same way
    /// the probe reports it.
    static func run(registry: ProviderRegistry, environment: ProviderEnvironment) async -> ProbeScanReport {
        var entries: [ProbeScanEntry] = []
        for kind in ProviderKind.allCases where kind != .manual {
            let detection: DetectionResult
            if let provider = registry.provider(for: kind) {
                detection = await provider.detect(in: environment)
            } else {
                detection = .notFound(ProbeRunner.noReaderSentence)
            }
            entries.append(ProbeScanEntry(
                kind: kind,
                name: ProviderCatalog.descriptor(for: kind).displayName,
                detection: detection
            ))
        }
        let templates = AgentTemplateCatalog.all.compactMap { template -> ProbeScanTemplate? in
            let detection = TemplateDetector.detect(template, in: environment)
            guard detection.isDetected else { return nil }
            return ProbeScanTemplate(id: template.id, name: template.displayName, detection: detection)
        }
        return ProbeScanReport(readAutomatically: entries, trackedByHand: templates)
    }
}
