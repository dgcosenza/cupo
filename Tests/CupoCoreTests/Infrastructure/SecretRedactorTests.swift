import Testing
@testable import CupoCore

/// The strict patterns of the redactor: each credential shape is removed, ordinary text is not changed and a second
/// pass does nothing. All values here are invented; none is a real credential.
@Suite struct SecretRedactorTests {
    private let mask = "[REDACTED]"

    @Test func bearerValuesAreRedacted() {
        let standalone = SecretRedactor.redact("Bearer sk-fake-1234567890")
        #expect(standalone == "Bearer \(mask)")
        #expect(!standalone.contains("sk-fake-1234567890"))
        let inHeader = SecretRedactor.redact("Authorization: Bearer sk-fake-1234567890")
        #expect(inHeader == "Authorization: \(mask)")
        #expect(!inHeader.contains("sk-fake-1234567890"))
    }

    @Test func authorizationHeaderValuesAreRedactedInPlainTextAndInJSON() {
        let plain = SecretRedactor.redact("Authorization: token ghp_1234567890abcdefghij")
        #expect(plain == "Authorization: \(mask)")
        let basic = SecretRedactor.redact("Authorization: Basic dXNlcjpwYXNzd29yZA==")
        #expect(basic == "Authorization: \(mask)")
        let json = SecretRedactor.redact(#""Authorization":"Bearer sk-ant-api03-12345678""#)
        #expect(json == #""Authorization":"\#(mask)""#)
        #expect(!json.contains("sk-ant-api03-12345678"))
    }

    @Test func providerKeyPrefixesAreRedacted() {
        let secrets = [
            "sk-abcdefgh12345678",
            "sk-or-v1-abcdefgh12345678",
            "sk-ant-api03-abcdefgh12345678",
            "ghp_abcdefgh1234567890abcdefghijklmnop",
            "gho_abcdefgh1234567890abcdefghijklmnop",
            "ghu_abcdefgh1234567890abcdefghijklmnop",
            "ghs_abcdefgh1234567890abcdefghijklmnop",
            "github_pat_11ABCDEFG0abcdefghijklmnopqrstuvwxyz",
            "xai-abcdefgh1234567890",
            "ya29.abcdefgh1234567890",
        ]
        for secret in secrets {
            let redacted = SecretRedactor.redact("value=\(secret) end")
            #expect(redacted == "value=\(mask) end")
            #expect(!redacted.contains(secret))
        }
    }

    @Test func aJWTIsRedactedOnlyWhenAllThreePartsAreBase64URLAndTheFirstStartsWithEyJ() {
        // A JWT-shaped fake: the three base64url parts are present, but it is not a signed token from any service.
        let jwt = "eyJaaaaaaaaaaaaaaaa.eyJbbbbbbbbbbbbbbbb.cccccccccccccccc"
        #expect(SecretRedactor.redact("token \(jwt)") == "token \(mask)")
        let notJWTs = [
            "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0",
            "eyJhbGciOiJIUzI1NiJ9.!!!.abcDEF123",
            "abcDEF123.eyJhbGciOiJIUzI1NiJ9.abcDEF123",
            "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.@@@",
        ]
        for notJWT in notJWTs {
            #expect(SecretRedactor.redact(notJWT) == notJWT)
        }
    }

    @Test func tokenQueryParameterValuesAreRedactedAndTheNamesAreKept() {
        let parameters = ["token", "access_token", "refresh_token", "api_key", "apikey", "key", "client_secret"]
        for name in parameters {
            let redacted = SecretRedactor.redact("https://api.example.test/v1?\(name)=fake-value-123456&other=1")
            #expect(redacted == "https://api.example.test/v1?\(name)=\(mask)&other=1")
            #expect(!redacted.contains("fake-value-123456"))
        }
    }

    @Test func ordinaryTextIsNotAltered() {
        let samples = [
            "api.openai.com",
            "1.2.3",
            "v1.0.0",
            "oauth_creds.json",
            "accounts.json",
            "Bearer of bad news",
            "Weekly usage by product: Grok Build 98% · Grok Tasks 2%",
            "The provider asked Cupo to wait 120 seconds before retrying.",
            "Cupo only sends requests to HTTPS addresses.",
            "",
        ]
        for sample in samples {
            #expect(SecretRedactor.redact(sample) == sample)
        }
    }

    @Test func redactionIsIdempotent() {
        let text = """
        Authorization: Bearer sk-fake-1234567890 at https://api.example.test/v1?key=fake-value-123456
        ghp_1234567890abcdefghijklmnop and ya29.abcdefgh1234567890
        """
        let once = SecretRedactor.redact(text)
        #expect(once.contains(mask))
        #expect(SecretRedactor.redact(once) == once)
    }
}
