import Foundation
import Testing
import CupoCore

/// One window as a test expects it. `resetsAt` is seconds since 1970; `nil` means the window has no reset time.
struct ClaudeCodeWindowExpectation {
    let id: String
    let kind: WindowKind
    let title: String
    let used: Double
    var resetsAt: Double? = nil
    var duration: Double? = nil
    var note: String? = nil
}

/// Checks the window ids, and then every field of each window, against the expectations in order.
/// Claude windows never belong to a group and are never disabled, so both are checked here too.
func expectClaudeWindows(_ actual: [QuotaWindow], _ expected: [ClaudeCodeWindowExpectation]) {
    #expect(actual.map(\.id) == expected.map(\.id))
    for (window, want) in zip(actual, expected) {
        #expect(window.kind == want.kind, "kind of \(want.id)")
        #expect(window.title == want.title, "title of \(want.id)")
        #expect(window.group == nil, "group of \(want.id)")
        #expect(window.isDisabled == false, "disabled flag of \(want.id)")
        #expect(abs(window.usedFraction - want.used) < 1e-9, "used fraction of \(want.id)")
        #expect(window.duration == want.duration, "duration of \(want.id)")
        #expect(window.note == want.note, "note of \(want.id)")
        if let resetSeconds = want.resetsAt {
            let actualSeconds = window.resetsAt?.timeIntervalSince1970 ?? .nan
            #expect(abs(actualSeconds - resetSeconds) < 1e-6, "reset instant of \(want.id)")
        } else {
            #expect(window.resetsAt == nil, "reset instant of \(want.id) should be unknown")
        }
    }
}

/// The three fake secrets of the Claude fixtures. No error may ever contain one.
let claudeCodeFakeSecrets = [
    "FAKE-CLAUDE-ACCESS-TOKEN",
    "FAKE-CLAUDE-REFRESH-TOKEN",
    "FAKE-CLAUDE-RENEWED-ACCESS-TOKEN",
]

/// Records an issue unless `error` exists and neither its message nor its full description contains a fake secret.
func expectClaudeErrorWithoutSecrets(_ error: (any Error)?) {
    guard let error else {
        Issue.record("Expected an error, but the call returned normally.")
        return
    }
    var texts = [String(describing: error)]
    if let providerError = error as? ProviderError {
        texts.append(providerError.message)
    }
    for text in texts {
        for secret in claudeCodeFakeSecrets {
            #expect(!text.contains(secret), "error text leaks a secret: \(text)")
        }
    }
}
