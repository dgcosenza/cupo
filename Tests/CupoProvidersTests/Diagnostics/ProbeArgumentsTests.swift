import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The `cupo-probe` command line: options, provider kinds, the usage text and the wrong command lines.
@Suite struct ProbeArgumentsTests {
    @Test func noArgumentsRunTheDefaultReport() {
        #expect(ProbeArguments.parse([]) == .probe(ProbeArguments.Options()))
    }

    @Test func defaultOptionsAreTextWithoutAccountsOrExplicitKinds() {
        let options = ProbeArguments.Options()
        #expect(options.json == false)
        #expect(options.showAccount == false)
        #expect(options.kinds == nil)
    }

    @Test func flagsAndKindsAreReadInAnyOrder() {
        let expected = ProbeArguments.Command.probe(ProbeArguments.Options(json: true, showAccount: true, kinds: [.codex]))
        #expect(ProbeArguments.parse(["--json", "--show-account", "codex"]) == expected)
        #expect(ProbeArguments.parse(["codex", "--show-account", "--json"]) == expected)
    }

    @Test func kindsKeepTheirOrderAndDropRepeats() {
        #expect(ProbeArguments.parse(["grokBot", "codex", "grokBot"])
            == .probe(ProbeArguments.Options(kinds: [.grokBot, .codex])))
    }

    @Test func everyProviderKindIsAccepted() {
        for kind in ProviderKind.allCases {
            #expect(ProbeArguments.parse([kind.rawValue]) == .probe(ProbeArguments.Options(kinds: [kind])))
        }
    }

    @Test func kindNamesMatchExactly() {
        #expect(ProbeArguments.parse(["Codex"]) == .invalid("Unknown provider kind \"Codex\"."))
    }

    @Test func unknownKindIsAWrongCommandLine() {
        #expect(ProbeArguments.parse(["nope"]) == .invalid("Unknown provider kind \"nope\"."))
    }

    @Test func emptyKindIsAWrongCommandLine() {
        #expect(ProbeArguments.parse([""]) == .invalid("Unknown provider kind \"\"."))
    }

    @Test func unknownOptionIsAWrongCommandLine() {
        #expect(ProbeArguments.parse(["--bogus"]) == .invalid("Unknown option \"--bogus\"."))
        #expect(ProbeArguments.parse(["-j"]) == .invalid("Unknown option \"-j\"."))
    }

    @Test func aWrongKindAfterAGoodKindStillFails() {
        #expect(ProbeArguments.parse(["--json", "codex", "nope"]) == .invalid("Unknown provider kind \"nope\"."))
    }

    @Test func firstProblemDecidesTheResult() {
        #expect(ProbeArguments.parse(["nope", "--help"]) == .invalid("Unknown provider kind \"nope\"."))
    }

    @Test func helpIsRequestedByLongOrShortFlag() {
        #expect(ProbeArguments.parse(["--help"]) == .help)
        #expect(ProbeArguments.parse(["-h"]) == .help)
        #expect(ProbeArguments.parse(["codex", "--help"]) == .help)
    }

    @Test func usageTextNamesEveryOptionAndEveryKind() {
        let usage = ProbeArguments.usage
        // The synopsis is the one in docs/PROVIDERS.md, character for character (the ellipsis is one character).
        #expect(usage.hasPrefix("Usage: cupo-probe [--json] [--show-account] [<provider kind> \u{2026}]"))
        #expect(usage.contains("--json"))
        #expect(usage.contains("--show-account"))
        #expect(usage.contains("-h, --help"))
        for kind in ProviderKind.allCases {
            #expect(usage.contains(kind.rawValue))
        }
    }

    // MARK: The token count (P10.4)

    @Test func tokensIsReadInAnyOrderWithTheOtherFlags() {
        let expected = ProbeArguments.Command.tokens(ProbeArguments.TokenOptions(json: true, kinds: [.codex]))
        #expect(ProbeArguments.parse(["--tokens", "--json", "codex"]) == expected)
        #expect(ProbeArguments.parse(["codex", "--json", "--tokens"]) == expected)
    }

    @Test func tokensWithNoKindsCountsEveryKindThatHasTokenLogs() {
        #expect(ProbeArguments.parse(["--tokens"]) == .tokens(ProbeArguments.TokenOptions()))
        #expect(ProbeArguments.TokenOptions().kinds == nil)
    }

    @Test func tokenKindsKeepTheirOrderAndDropRepeats() {
        #expect(ProbeArguments.parse(["--tokens", "codex", "claudeCode", "codex"])
            == .tokens(ProbeArguments.TokenOptions(kinds: [.codex, .claudeCode])))
    }

    @Test func showAccountIsAWrongCommandLineWithTokens() {
        #expect(ProbeArguments.parse(["--tokens", "--show-account"]) == .invalid("--show-account does not apply to --tokens."))
    }

    @Test func aKindWithoutTokenLogsIsAWrongCommandLineWithTokens() {
        #expect(ProbeArguments.parse(["--tokens", "geminiApp"]) == .invalid("Cupo reads no token logs for \"geminiApp\"."))
    }

    @Test func aKindIsAcceptedWithTokensWhenTheReadersOfTheCallerHaveItsLogs() {
        #expect(ProbeArguments.parse(["--tokens", "grokBot"], tokenKinds: [.grokBot])
            == .tokens(ProbeArguments.TokenOptions(kinds: [.grokBot])))
    }

    @Test func anUnknownKindStillComesFirstWithTokens() {
        #expect(ProbeArguments.parse(["--tokens", "nope"]) == .invalid("Unknown provider kind \"nope\"."))
    }

    @Test func helpWithTokensIsStillHelp() {
        #expect(ProbeArguments.parse(["--tokens", "-h"]) == .help)
    }

    @Test func theUsageDescribesTheTokensModeAndItsOption() {
        #expect(ProbeArguments.usage.contains("cupo-probe --tokens [--json] [<provider kind> …]"))
        #expect(ProbeArguments.usage.contains("--tokens"))
    }
}

