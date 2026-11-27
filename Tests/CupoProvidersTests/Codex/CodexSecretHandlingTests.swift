import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// Tokens never leave the sign-in file except as the bearer header of the usage request. The refresh token and the
/// identity token are never read or sent, and no host other than `chatgpt.com` and the local CLI is ever contacted.
@Suite struct CodexSecretHandlingTests {
    private let provider = CodexProvider()
    private let cliURL = URL(fileURLWithPath: "/usr/local/bin/codex")

    /// The values from `CodexTestSupport.secrets` that `texts` contain.
    private func leaked(_ texts: [String]) -> [String] {
        texts.flatMap { text in CodexTestSupport.secrets.filter { text.contains($0) } }
    }

    /// Each failure path, set up with a credential in the file, the response or the CLI’s reply.
    private let failureScenarios: [(name: String, setUp: (TestParts) -> Void)] = [
        ("API key sign-in", { CodexTestSupport.writeAuth($0.files, CodexFixtures.authAPIKey) }),
        ("signed out", { CodexTestSupport.writeAuth($0.files, #"{"tokens":null,"OPENAI_API_KEY":null}"#) }),
        ("auth file that is not JSON", { CodexTestSupport.writeAuth($0.files, "FAKE-CODEX-ACCESS-TOKEN {") }),
        ("200 body that is not JSON", { parts in
            CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
            CodexTestSupport.usageRoute(parts.http, status: 200, json: "FAKE-CODEX-ACCESS-TOKEN not json")
        }),
        ("200 body without limits", { parts in
            CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
            CodexTestSupport.usageRoute(parts.http, status: 200, json: #"{"email":"FAKE-CODEX-ACCESS-TOKEN"}"#)
        }),
        ("rate limited", { parts in
            CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
            CodexTestSupport.usageRoute(parts.http, status: 429, json: "FAKE-CODEX-ACCESS-TOKEN", headers: ["Retry-After": "9"])
        }),
        ("server error", { parts in
            CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
            CodexTestSupport.usageRoute(parts.http, status: 503, json: "FAKE-CODEX-ACCESS-TOKEN")
        }),
        ("unexpected status", { parts in
            CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
            CodexTestSupport.usageRoute(parts.http, status: 418, json: "FAKE-CODEX-ACCESS-TOKEN")
        }),
        ("rejected, no CLI", { parts in
            CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
            CodexTestSupport.usageRoute(parts.http, status: 403, json: "{}")
        }),
        ("rejected, CLI reply echoes credentials", { parts in
            CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
            CodexTestSupport.usageRoute(parts.http, status: 401, json: "{}")
            parts.processes.setTool("codex", at: URL(fileURLWithPath: "/usr/local/bin/codex"))
            parts.processes.onConverse(tool: "codex") { _, _ in
                [#"{"id":1,"error":{"message":"FAKE-CODEX-ACCESS-TOKEN FAKE-CODEX-REFRESH-TOKEN FAKE-OPENAI-API-KEY"}}"#]
            }
        }),
        ("rejected, CLI silent", { parts in
            CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
            CodexTestSupport.usageRoute(parts.http, status: 401, json: "{}")
            parts.processes.setTool("codex", at: URL(fileURLWithPath: "/usr/local/bin/codex"))
            parts.processes.onConverse(tool: "codex") { _, _ in ["FAKE-ID-TOKEN"] }
        }),
        ("rejected, CLI cannot start", { parts in
            CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
            CodexTestSupport.usageRoute(parts.http, status: 401, json: "{}")
            parts.processes.setTool("codex", at: URL(fileURLWithPath: "/usr/local/bin/codex"))
        }),
    ]

    /// Every error the provider throws, on every failure path, is free of the fixture credentials and the account identifier.
    @Test func noErrorMessageOnAnyFailurePathContainsASecret() async {
        for scenario in failureScenarios {
            let parts = TestEnvironment.make()
            scenario.setUp(parts)
            let error = await CodexTestSupport.thrownError {
                try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
            }
            #expect(error != nil, "\(scenario.name) should fail")
            let texts = error.map(CodexTestSupport.texts(of:)) ?? []
            #expect(leaked(texts).isEmpty, "\(scenario.name) leaked \(leaked(texts))")
        }
    }

    @Test func nonProviderErrorDescribingACredentialDoesNotLeakIt() async {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        parts.http.on("GET", urlContaining: "wham/usage") { _ in
            throw LeakyTransportError()
        }

        let error = await CodexTestSupport.thrownError {
            try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)
        }

        #expect(error as? ProviderError == .invalidResponse("Codex sent a response Cupo could not read."))
        #expect(leaked(error.map(CodexTestSupport.texts(of:)) ?? []).isEmpty)
    }

    @Test func readingsCarryNoSecrets() async throws {
        let usage = TestEnvironment.make()
        CodexTestSupport.writeAuth(usage.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(usage.http, status: 200, json: CodexFixtures.usage)
        let fromAPI = try await provider.fetchUsage(for: CodexTestSupport.account(), in: usage.environment)

        let bridge = TestEnvironment.make()
        CodexTestSupport.writeAuth(bridge.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(bridge.http, status: 401, json: "{}")
        bridge.processes.setTool("codex", at: cliURL)
        bridge.processes.onConverse(tool: "codex") { _, _ in CodexFixtures.appServerLines }
        let fromCLI = try await provider.fetchUsage(for: CodexTestSupport.account(), in: bridge.environment)

        #expect(leaked([String(describing: fromAPI), String(describing: fromCLI)]).isEmpty)
    }

    @Test func refreshTokenAndIdentityTokenAreNeverSent() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 401, json: "{}")
        parts.processes.setTool("codex", at: cliURL)
        parts.processes.onConverse(tool: "codex") { _, _ in CodexFixtures.appServerLines }

        _ = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)

        let sent = parts.http.requests.map { request in
            request.url.absoluteString + request.headers.map { "\($0.key): \($0.value)" }.joined()
        } + parts.processes.invocations.map { invocation in
            invocation.arguments.joined(separator: " ") + invocation.stdinLines.joined(separator: "\n")
        }
        #expect(!sent.isEmpty)
        for text in sent {
            #expect(!text.contains("FAKE-CODEX-REFRESH-TOKEN"))
            #expect(!text.contains("FAKE-ID-TOKEN"))
        }
    }

    @Test func accessTokenTravelsOnlyInTheBearerHeader() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 200, json: CodexFixtures.usage)

        _ = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)

        let requests = parts.http.requests
        #expect(requests.count == 1)
        for request in requests {
            #expect(!request.url.absoluteString.contains("FAKE-CODEX-ACCESS-TOKEN"))
            #expect(request.body == nil)
            for (name, value) in request.headers where name != "Authorization" {
                #expect(!value.contains("FAKE-CODEX-ACCESS-TOKEN"), "header \(name) carries the access token")
            }
            #expect(request.headers["Authorization"] == "Bearer FAKE-CODEX-ACCESS-TOKEN")
        }
    }

    @Test func onlyTheUsageEndpointOnChatGPTAndTheLocalCLIAreUsed() async throws {
        let parts = TestEnvironment.make()
        CodexTestSupport.writeAuth(parts.files, CodexFixtures.authChatGPT)
        CodexTestSupport.usageRoute(parts.http, status: 401, json: "{}")
        parts.processes.setTool("codex", at: cliURL)
        parts.processes.onConverse(tool: "codex") { _, _ in CodexFixtures.appServerLines }

        _ = try await provider.fetchUsage(for: CodexTestSupport.account(), in: parts.environment)

        for request in parts.http.requests {
            #expect(request.url.host == "chatgpt.com")
            #expect(request.url.path == "/backend-api/wham/usage")
        }
        #expect(parts.processes.invocations.count == 1)
        for invocation in parts.processes.invocations {
            #expect(invocation.executable.lastPathComponent == "codex")
            #expect(invocation.arguments == ["app-server"])
        }
    }
}

/// A transport failure whose description contains a credential, to prove the provider never repeats it.
private struct LeakyTransportError: Error, CustomStringConvertible, Sendable {
    var description: String { "FAKE-CODEX-ACCESS-TOKEN" }
}
