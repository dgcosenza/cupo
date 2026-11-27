import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Where the OpenRouter key comes from: the env-style file format, OpenCode's auth file, and the order of the sources.
@Suite struct OpenCodeKeySourceTests {
    // MARK: The env-style format

    @Test func aPlainAssignmentIsTheKey() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY=FAKE-OPENROUTER-KEY") == "FAKE-OPENROUTER-KEY")
    }

    @Test func doubleAndSingleQuotesAreRemoved() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY=\"FAKE-OPENROUTER-KEY\"") == "FAKE-OPENROUTER-KEY")
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY='FAKE-OPENROUTER-KEY'") == "FAKE-OPENROUTER-KEY")
    }

    @Test func aLeadingExportIsIgnored() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "export OPENROUTER_API_KEY=FAKE-OPENROUTER-KEY") == "FAKE-OPENROUTER-KEY")
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "export\tOPENROUTER_API_KEY=FAKE-OPENROUTER-KEY") == "FAKE-OPENROUTER-KEY")
    }

    @Test func aNameThatMerelyStartsWithExportIsNotChanged() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "exportOPENROUTER_API_KEY=FAKE-OPENROUTER-KEY") == nil)
    }

    @Test func commentLinesAreSkipped() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "# OPENROUTER_API_KEY=FAKE-OPENROUTER-KEY") == nil)
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "  # OPENROUTER_API_KEY=FAKE\nOPENROUTER_API_KEY=FAKE-OPENROUTER-KEY")
            == "FAKE-OPENROUTER-KEY")
    }

    @Test func anInlineCommentEndsAnUnquotedValue() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY=FAKE-OPENROUTER-KEY # the key") == "FAKE-OPENROUTER-KEY")
    }

    @Test func aHashInsideAValueIsPartOfIt() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY=FAKE#1") == "FAKE#1")
    }

    @Test func aQuotedValueKeepsItsHashAndItsCommentIsIgnored() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY=\"FAKE#1\" # note") == "FAKE#1")
    }

    @Test func theLastAssignmentWins() {
        let text = "OPENROUTER_API_KEY=FAKE-FIRST\nOPENROUTER_API_KEY=FAKE-SECOND\n"
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: text) == "FAKE-SECOND")
    }

    @Test func anEmptyLastAssignmentLeavesNoKey() {
        // As in a shell, the last assignment is the value, even when it is empty.
        let text = "OPENROUTER_API_KEY=FAKE-FIRST\nOPENROUTER_API_KEY=\n"
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: text) == nil)
    }

    @Test func aFileWithoutTheNameGivesNoKey() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "MISTRAL_API_KEY=FAKE-MISTRAL-KEY\n") == nil)
    }

    @Test func anEmptyValueGivesNoKey() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY=") == nil)
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY=\"\"") == nil)
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY=  # only a comment") == nil)
    }

    @Test func spacesAroundTheEqualsSignAreIgnored() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY = FAKE-OPENROUTER-KEY") == "FAKE-OPENROUTER-KEY")
    }

    @Test func aValueKeepsEveryEqualsSignAfterTheFirst() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "OPENROUTER_API_KEY=abc=def") == "abc=def")
    }

    @Test func windowsLineEndingsAreAccepted() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: "A=1\r\nOPENROUTER_API_KEY=FAKE-OPENROUTER-KEY\r\n") == "FAKE-OPENROUTER-KEY")
    }

    @Test func theFixtureFileGivesTheFixtureKey() {
        #expect(OpenCodeKeySource.openRouterKey(inEnvText: OpenCodeFixtures.keysEnv) == "FAKE-OPENROUTER-KEY")
    }

    // MARK: OpenCode's auth file

    @Test func theOpenRouterApiKeyOfTheAuthFileIsTheKey() {
        #expect(OpenCodeKeySource.openRouterKey(inAuthData: Data(OpenCodeFixtures.authJSON.utf8)) == "FAKE-OPENROUTER-KEY-FROM-AUTH")
    }

    @Test func anEntryThatIsNotAnApiKeyGivesNoKey() {
        let oauth = #"{"openrouter":{"type":"oauth","key":"FAKE-NOT-A-KEY"}}"#
        #expect(OpenCodeKeySource.openRouterKey(inAuthData: Data(oauth.utf8)) == nil)
        #expect(OpenCodeKeySource.openRouterKey(inAuthData: Data(#"{"anthropic":{"type":"api","key":"x"}}"#.utf8)) == nil)
    }

    @Test func aMalformedAuthFileOrABlankKeyGivesNoKey() {
        #expect(OpenCodeKeySource.openRouterKey(inAuthData: Data("{".utf8)) == nil)
        #expect(OpenCodeKeySource.openRouterKey(inAuthData: Data(#"{"openrouter":{"type":"api","key":"  "}}"#.utf8)) == nil)
        #expect(OpenCodeKeySource.openRouterKey(inAuthData: Data("[]".utf8)) == nil)
    }

    // MARK: Discovery order

    @Test func theKeysFileSettingIsUsedWhenItExists() {
        let rig = OpenCodeRig()
        rig.write("OPENROUTER_API_KEY=FAKE-CUSTOM-KEY\n", at: URL(fileURLWithPath: "/Users/tester/keys/custom.env"))
        rig.write("OPENROUTER_API_KEY=FAKE-DEFAULT-KEY\n", at: OpenCodeRig.keysFile)
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.keysFilePath: "~/keys/custom.env"])
        #expect(OpenCodeKeySource.openRouterKey(for: account, in: rig.environment) == "FAKE-CUSTOM-KEY")
    }

    @Test func aKeysFileSettingThatNamesNoFileFallsBackToTheDefaultKeysFile() {
        let rig = OpenCodeRig()
        rig.write("OPENROUTER_API_KEY=FAKE-DEFAULT-KEY\n", at: OpenCodeRig.keysFile)
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.keysFilePath: "~/keys/missing.env"])
        #expect(OpenCodeKeySource.openRouterKey(for: account, in: rig.environment) == "FAKE-DEFAULT-KEY")
    }

    @Test func theDefaultKeysFileComesBeforeTheAuthFile() {
        let rig = OpenCodeRig()
        rig.write("OPENROUTER_API_KEY=FAKE-DEFAULT-KEY\n", at: OpenCodeRig.keysFile)
        rig.write(OpenCodeFixtures.authJSON, at: OpenCodeRig.authFile)
        #expect(OpenCodeKeySource.openRouterKey(for: OpenCodeRig.account(), in: rig.environment) == "FAKE-DEFAULT-KEY")
    }

    @Test func theAuthFileIsUsedWhenNoKeysFileExists() {
        let rig = OpenCodeRig()
        rig.write(OpenCodeFixtures.authJSON, at: OpenCodeRig.authFile)
        #expect(OpenCodeKeySource.openRouterKey(for: OpenCodeRig.account(), in: rig.environment) == "FAKE-OPENROUTER-KEY-FROM-AUTH")
    }

    @Test func aKeysFileWithoutTheKeyDoesNotHideTheKeyOfTheAuthFile() {
        // The keys file exists but names no OpenRouter key, so the first source that holds one is the auth file.
        let rig = OpenCodeRig()
        rig.write(OpenCodeFixtures.keysEnv.replacingOccurrences(of: "OPENROUTER_API_KEY", with: "OTHER_KEY"), at: OpenCodeRig.keysFile)
        rig.write(OpenCodeFixtures.authJSON, at: OpenCodeRig.authFile)
        #expect(OpenCodeKeySource.openRouterKey(for: OpenCodeRig.account(), in: rig.environment) == "FAKE-OPENROUTER-KEY-FROM-AUTH")
    }

    @Test func anUnreadableDefaultKeysFileFallsThroughToTheAuthFile() {
        let rig = OpenCodeRig()
        // A folder where the keys file should be: it exists, but its contents cannot be read, so it holds no key.
        rig.write("OPENROUTER_API_KEY=FAKE-DEFAULT-KEY\n", at: URL(fileURLWithPath: "/Users/tester/.config/opencode/keys.env/inner.txt"))
        rig.write(OpenCodeFixtures.authJSON, at: OpenCodeRig.authFile)
        #expect(OpenCodeKeySource.openRouterKey(for: OpenCodeRig.account(), in: rig.environment) == "FAKE-OPENROUTER-KEY-FROM-AUTH")
    }

    @Test func anOverrideWithoutTheKeyFallsThroughToTheDefaultKeysFile() {
        let rig = OpenCodeRig()
        rig.write("OPENROUTER_API_KEY=\n", at: URL(fileURLWithPath: "/Users/tester/keys/custom.env"))
        rig.write("OPENROUTER_API_KEY=FAKE-DEFAULT-KEY\n", at: OpenCodeRig.keysFile)
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.keysFilePath: "~/keys/custom.env"])
        #expect(OpenCodeKeySource.openRouterKey(for: account, in: rig.environment) == "FAKE-DEFAULT-KEY")
    }

    @Test func anOverrideAndADefaultWithoutTheKeyFallThroughToTheAuthFile() {
        let rig = OpenCodeRig()
        rig.write("OTHER_KEY=FAKE-OTHER\n", at: URL(fileURLWithPath: "/Users/tester/keys/custom.env"))
        rig.write("OTHER_KEY=FAKE-OTHER\n", at: OpenCodeRig.keysFile)
        rig.write(OpenCodeFixtures.authJSON, at: OpenCodeRig.authFile)
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.keysFilePath: "~/keys/custom.env"])
        #expect(OpenCodeKeySource.openRouterKey(for: account, in: rig.environment) == "FAKE-OPENROUTER-KEY-FROM-AUTH")
    }

    @Test func anUnreadableOverrideFallsThroughToTheDefaultKeysFile() {
        let rig = OpenCodeRig()
        // The override names a folder: it exists, but its contents cannot be read.
        rig.write("OPENROUTER_API_KEY=FAKE-CUSTOM-KEY\n", at: URL(fileURLWithPath: "/Users/tester/keys/custom.env/inner.txt"))
        rig.write("OPENROUTER_API_KEY=FAKE-DEFAULT-KEY\n", at: OpenCodeRig.keysFile)
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.keysFilePath: "~/keys/custom.env"])
        #expect(OpenCodeKeySource.openRouterKey(for: account, in: rig.environment) == "FAKE-DEFAULT-KEY")
    }

    @Test func aBlankKeyInTheOverrideFallsThroughToTheDefaultKeysFile() {
        let rig = OpenCodeRig()
        rig.write("OPENROUTER_API_KEY=\"\"\n", at: URL(fileURLWithPath: "/Users/tester/keys/custom.env"))
        rig.write("OPENROUTER_API_KEY=FAKE-DEFAULT-KEY\n", at: OpenCodeRig.keysFile)
        let account = OpenCodeRig.account(settings: [ProviderSettingKey.keysFilePath: "~/keys/custom.env"])
        #expect(OpenCodeKeySource.openRouterKey(for: account, in: rig.environment) == "FAKE-DEFAULT-KEY")
    }

    @Test func whenEverySourceHoldsNoOpenRouterKeyThereIsNoKey() {
        let rig = OpenCodeRig()
        rig.write("OPENROUTER_API_KEY=\n", at: OpenCodeRig.keysFile)
        rig.write(#"{"anthropic":{"type":"api","key":"FAKE-OTHER-KEY"}}"#, at: OpenCodeRig.authFile)
        #expect(OpenCodeKeySource.openRouterKey(for: OpenCodeRig.account(), in: rig.environment) == nil)
    }

    @Test func noSourceAtAllGivesNoKey() {
        #expect(OpenCodeKeySource.openRouterKey(for: OpenCodeRig.account(), in: OpenCodeRig().environment) == nil)
    }

    // MARK: Size limit

    @Test func aKeysFileLargerThanTheLimitHoldsNoKeyEvenWhenTheKeyComesFirst() {
        // The key is at the start, but the file is too large to be a keys file, so it is not read as one.
        let rig = OpenCodeRig()
        let filler = String(repeating: "# filler\n", count: OpenCodeKeySource.maximumKeysFileBytes / 9 + 1)
        rig.write("OPENROUTER_API_KEY=FAKE-LARGE-FILE-KEY\n" + filler, at: OpenCodeRig.keysFile)
        #expect(OpenCodeKeySource.openRouterKey(for: OpenCodeRig.account(), in: rig.environment) == nil)
    }

    @Test func aKeysFileOfExactlyTheLimitIsRead() {
        let rig = OpenCodeRig()
        let head = "OPENROUTER_API_KEY=FAKE-EXACT-LIMIT-KEY\n"
        let filler = String(repeating: "#", count: OpenCodeKeySource.maximumKeysFileBytes - head.utf8.count)
        rig.write(head + filler, at: OpenCodeRig.keysFile)
        #expect(OpenCodeKeySource.openRouterKey(for: OpenCodeRig.account(), in: rig.environment) == "FAKE-EXACT-LIMIT-KEY")
    }
}
