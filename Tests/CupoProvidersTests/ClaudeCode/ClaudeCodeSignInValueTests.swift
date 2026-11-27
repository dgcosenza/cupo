import Foundation
import Testing
import CupoCore
@testable import CupoProviders

/// The secret is parsed into the access token, returned on its own, and a session value that describes the sign-in.
/// No stored property of the session may carry the token, so nothing that outlives the parse can hold it.
@Suite struct ClaudeCodeSignInValueTests {
    @Test func theParsedSessionHoldsNoTokenInAnyStoredProperty() throws {
        let signIn = try ClaudeCodeCredentials.parse(Data(ClaudeCodeTestSupport.secret().utf8))
        let stored = Mirror(reflecting: signIn.session).children.compactMap { $0.value as? String }
        #expect(!stored.contains(ClaudeCodeTestSupport.fixtureAccessToken))
        #expect(signIn.accessToken == ClaudeCodeTestSupport.fixtureAccessToken)
    }
}
