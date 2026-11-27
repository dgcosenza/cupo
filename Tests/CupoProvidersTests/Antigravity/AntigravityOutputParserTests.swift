import Foundation
import Testing
@testable import CupoCore
@testable import CupoProviders

/// Reading the CLI’s output: the JSON object, the success rule, and the classification of every other run.
@Suite struct AntigravityOutputParserTests {
    private let signedOut = "Antigravity is signed out. Open Antigravity or run `agy` to sign in."
    private let unreadable = "The Antigravity CLI returned an answer Cupo could not read."

    private func output(_ stdout: String, exit: Int32 = 0, stderr: String = "") -> ProcessOutput {
        ProcessOutput(exitCode: exit, stdout: Data(stdout.utf8), stderr: Data(stderr.utf8))
    }

    /// The `/usage` document the parser returns for `output`, or `nil` when it throws.
    private func document(_ output: ProcessOutput) -> JSONValue? {
        try? AntigravityOutputParser.usageDocument(from: output)
    }

    /// The `ProviderError` the parser throws for `output`, or `nil` when it returns a document.
    private func failure(_ output: ProcessOutput) -> ProviderError? {
        do {
            _ = try AntigravityOutputParser.usageDocument(from: output)
            return nil
        } catch let error as ProviderError {
            return error
        } catch {
            return nil
        }
    }

    // MARK: Successful answers

    @Test func fixtureOutputYieldsItsUsageDocument() throws {
        let value = try AntigravityOutputParser.usageDocument(from: output(AntigravityFixtures.usageOutput))
        #expect(value["status"].stringValue == "SUCCESS")
        #expect(value["command"]["data"]["groups"].arrayValue?.count == 2)
    }

    @Test func textBeforeAndAfterTheJSONObjectIsTolerated() throws {
        let stdout = "Fetching your quota.\n" + AntigravityFixtures.usageOutput + "Finished.\n"
        let value = try AntigravityOutputParser.usageDocument(from: output(stdout))
        #expect(value["status"].stringValue == "SUCCESS")
        #expect(value["command"]["data"]["groups"].arrayValue?.count == 2)
    }

    @Test func emptyGroupListIsAUsableAnswer() throws {
        let stdout = #"{"status":"SUCCESS","command":{"data":{"groups":[]}}}"#
        let value = try AntigravityOutputParser.usageDocument(from: output(stdout))
        #expect(value["command"]["data"]["groups"].arrayValue?.isEmpty == true)
    }

    @Test func signInWordsInASuccessfulAnswerAreNotTreatedAsFailure() throws {
        // The phrases only classify a run that failed. A successful answer that mentions "login" is still an answer.
        let stdout = #"{"status":"SUCCESS","command":{"data":{"groups":[{"name":"Models","description":"Login pages are not models.","buckets":[]}]}}}"#
        let value = try AntigravityOutputParser.usageDocument(from: output(stdout))
        #expect(value["status"].stringValue == "SUCCESS")
    }

    // MARK: Runs that are not successful answers

    @Test func nonzeroExitIsAFailureEvenWhenTheDocumentLooksUsable() {
        #expect(failure(output(AntigravityFixtures.usageOutput, exit: 1)) == .invalidResponse(unreadable))
    }

    @Test func outputWithoutAnyBraceIsUnreadable() {
        #expect(failure(output("usage: no answer was printed")) == .invalidResponse(unreadable))
    }

    @Test func emptyOutputIsUnreadable() {
        #expect(failure(output("")) == .invalidResponse(unreadable))
    }

    @Test func malformedJSONIsUnreadable() {
        #expect(failure(output(#"{"status":"SUCCESS",}"#)) == .invalidResponse(unreadable))
    }

    @Test func closingBraceBeforeOpeningBraceIsUnreadable() {
        #expect(failure(output("} then {")) == .invalidResponse(unreadable))
    }

    @Test func statusOtherThanSuccessIsUnreadable() {
        let stdout = #"{"status":"FAILED","response":"The quota service did not answer."}"#
        #expect(failure(output(stdout)) == .invalidResponse(unreadable))
    }

    @Test func statusComparisonIsExact() {
        let stdout = #"{"status":"success","command":{"data":{"groups":[]}}}"#
        #expect(document(output(stdout)) == nil)
        #expect(failure(output(stdout)) == .invalidResponse(unreadable))
    }

    @Test func documentWithoutGroupsIsUnreadable() {
        let stdout = #"{"status":"SUCCESS","command":{"name":"usage","data":{}}}"#
        #expect(failure(output(stdout)) == .invalidResponse(unreadable))
    }

    @Test func groupsThatAreNotAnArrayAreUnreadable() {
        let stdout = #"{"status":"SUCCESS","command":{"data":{"groups":{"name":"Models"}}}}"#
        #expect(failure(output(stdout)) == .invalidResponse(unreadable))
    }

    @Test func documentWithoutCommandIsUnreadable() {
        #expect(failure(output(#"{"status":"SUCCESS"}"#)) == .invalidResponse(unreadable))
    }

    // MARK: Sign-in classification

    @Test(arguments: [
        "You are not logged in.",
        "Please SIGN IN first.",
        "Run agy LOGIN to continue.",
        "NOT LOGGED IN",
    ])
    func signInPhrasesInStdoutNeedAuthentication(text: String) {
        #expect(failure(output(text, exit: 1)) == .needsAuthentication(signedOut))
    }

    @Test func signInPhraseInStderrNeedsAuthentication() {
        #expect(failure(output("", exit: 1, stderr: "Error: not logged in")) == .needsAuthentication(signedOut))
    }

    @Test func signInPhraseInAFailedJSONAnswerNeedsAuthentication() {
        let stdout = #"{"status":"FAILED","response":"Please login to continue."}"#
        #expect(failure(output(stdout)) == .needsAuthentication(signedOut))
    }

    @Test func plainSignInMessageOnASuccessfulExitStillNeedsAuthentication() {
        // Exit 0 with no document is still a failure, and the message names the sign-in.
        #expect(failure(output("Please sign in to Antigravity.", exit: 0)) == .needsAuthentication(signedOut))
    }

    @Test func logInWithASpaceIsNotASignInPhrase() {
        #expect(failure(output("Please log in to continue.", exit: 1)) == .invalidResponse(unreadable))
    }
}
