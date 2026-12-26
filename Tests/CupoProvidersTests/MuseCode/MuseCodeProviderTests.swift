import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

@Suite("Meta Muse Code provider")
struct MuseCodeProviderTests {
    private let provider = MuseCodeProvider()
    private let now = TestEnvironment.referenceNow

    private func museAccount(
        name: String = "Muse Code",
        settings: [String: String] = [:],
        manualWindows: [ManualWindow] = []
    ) -> AgentAccount {
        AgentAccount(
            name: name,
            provider: .museCode,
            settings: settings,
            manualWindows: manualWindows,
            createdAt: now
        )
    }

    // MARK: - Live HTTP Quota API

    @Test("Active POST /muse-code/key parses subs_usage 5h, weekly, requests_remaining, and tier mapping")
    func activeLiveQuotaWithWeeklyAndRequestsRemaining() async throws {
        let parts = TestEnvironment.make(now: now)
        let authFile = TestEnvironment.home.appendingPathComponent(".config/muse/auth.json")
        parts.files.setFile(authFile, #"{"token":"dca:test-fixture-active-001","email":"dev@example.com"}"#)

        parts.http.on("POST", urlContaining: "api.meta.ai/muse-code/key", status: 200, json: """
        {
            "auth_status": "authenticated",
            "tier": "power_usage",
            "subs_usage": {
                "window_seconds": 18000,
                "used_percent": 42.5,
                "reset_in_seconds": 7200,
                "requests_remaining": 148,
                "requests_limit": 250,
                "weekly": {
                    "window_seconds": 604800,
                    "used_percent": 18.0,
                    "reset_in_seconds": 345600
                }
            }
        }
        """)

        let reading = try await provider.fetchUsage(for: museAccount(), in: parts.environment)
        #expect(reading.source == .liveAPI)
        #expect(reading.planName == "Power")
        #expect(reading.accountLabel == "dev@example.com")
        #expect(reading.windows.count == 2)

        let fiveHour = try #require(reading.windows.first { $0.kind == .fiveHour })
        #expect(fiveHour.id == "five_hour")
        #expect(fiveHour.title == "5-hour window")
        #expect(abs(fiveHour.usedFraction - 0.425) < 1e-6)
        #expect(fiveHour.duration == 18_000)
        #expect(fiveHour.resetsAt == now.addingTimeInterval(7_200))

        let weekly = try #require(reading.windows.first { $0.kind == .weekly })
        #expect(weekly.id == "weekly")
        #expect(weekly.title == "Weekly")
        #expect(abs(weekly.usedFraction - 0.18) < 1e-6)
        #expect(weekly.duration == 604_800)
        #expect(weekly.resetsAt == now.addingTimeInterval(345_600))

        #expect(reading.facts == [UsageFact(label: "Requests remaining", value: "148 of 250")])

        let req = try #require(parts.http.requests.first)
        #expect(req.method == "POST")
        #expect(req.url.absoluteString == "https://api.meta.ai/muse-code/key")
        #expect(req.headers["Authorization"] == "Bearer dca:test-fixture-active-001")
        #expect(req.headers["Content-Type"] == "application/json")
    }

    @Test("Tier normalization covers Everyday, High, Power, Maximum, Contributor, and Free")
    func tierNormalization() {
        #expect(MuseCodeTier.normalize("everyday_usage") == "Everyday")
        #expect(MuseCodeTier.normalize("high_usage") == "High")
        #expect(MuseCodeTier.normalize("power_usage") == "Power")
        #expect(MuseCodeTier.normalize("maximum_usage") == "Maximum")
        #expect(MuseCodeTier.normalize("contributor") == "Contributor")
        #expect(MuseCodeTier.normalize("free") == "Free")
        #expect(MuseCodeTier.normalize("max_usage") == "Maximum")
        #expect(MuseCodeTier.normalize("  ") == nil)
    }

    @Test("Idle 200 response with omitted or null subs_usage returns clean 0% 5-hour window, not an error")
    func idleWindowWhenSubsUsageOmittedOrNull() async throws {
        for body in [
            #"{"auth_status":"authenticated","tier":"everyday_usage"}"#,
            #"{"auth_status":"authenticated","tier":"high_usage","subs_usage":null}"#,
        ] {
            let parts = TestEnvironment.make(now: now)
            parts.files.setFile(
                TestEnvironment.home.appendingPathComponent(".config/muse/auth.json"),
                #"{"access_token":"dca:test-fixture-idle-001"}"#
            )
            parts.http.on("POST", urlContaining: "api.meta.ai/muse-code/key", status: 200, json: body)

            let reading = try await provider.fetchUsage(for: museAccount(), in: parts.environment)
            #expect(reading.source == .liveAPI)
            #expect(reading.windows.count == 1)
            let window = try #require(reading.windows.first)
            #expect(window.kind == .fiveHour)
            #expect(window.usedFraction == 0)
            #expect(window.duration == 18_000)
            #expect(window.resetsAt == nil)
            #expect(window.hasCurrentReading)
            #expect(window.note == "No usage in current 5-hour window")
        }
    }

    @Test("401/403 with LLM_ key emits actionable device-code guidance vs expired dca: session")
    func authErrorGuidanceLLMKeyVsExpiredDeviceCodeToken() async {
        // Case 1: LLM_ inference key
        let llmParts = TestEnvironment.make(
            now: now,
            environmentVariables: ["META_API_KEY": "LLM_0000000001"]
        )
        llmParts.http.on("POST", urlContaining: "api.meta.ai/muse-code/key", status: 401, json: #"{"error":"unauthorized"}"#)
        do {
            _ = try await provider.fetchUsage(for: museAccount(), in: llmParts.environment)
            Issue.record("Expected needsAuthentication for LLM_ key")
        } catch let error as ProviderError {
            guard case .needsAuthentication = error else {
                Issue.record("Expected needsAuthentication, got \(error)")
                return
            }
            let message = error.message
            #expect(message.contains("muse login"))
            #expect(message.contains("dca:"))
            #expect(message.contains("LLM_"))
            #expect(!message.contains("LLM_0000000001"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        // Case 2: Expired dca: token
        let dcaParts = TestEnvironment.make(now: now)
        dcaParts.files.setFile(
            TestEnvironment.home.appendingPathComponent(".config/muse/auth.json"),
            #"{"token":"dca:test-fixture-expired-001"}"#
        )
        dcaParts.http.on("POST", urlContaining: "api.meta.ai/muse-code/key", status: 403, json: #"{"error":"expired"}"#)
        do {
            _ = try await provider.fetchUsage(for: museAccount(), in: dcaParts.environment)
            Issue.record("Expected needsAuthentication for expired dca: token")
        } catch let error as ProviderError {
            guard case .needsAuthentication = error else {
                Issue.record("Expected needsAuthentication, got \(error)")
                return
            }
            let message = error.message
            #expect(message.contains("muse login"))
            #expect(!message.contains("LLM_"))
            #expect(!message.contains("dca:test-fixture-expired-001"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test("429 rate limited respects Retry-After header cleanly")
    func rateLimitedWithRetryAfter() async {
        let parts = TestEnvironment.make(now: now)
        parts.files.setFile(
            TestEnvironment.home.appendingPathComponent(".config/muse/auth.json"),
            #"{"token":"dca:test-fixture-rl-001"}"#
        )
        parts.http.on(
            "POST",
            urlContaining: "api.meta.ai/muse-code/key",
            status: 429,
            json: #"{"error":"rate_limited"}"#,
            headers: ["Retry-After": "90"]
        )

        do {
            _ = try await provider.fetchUsage(for: museAccount(), in: parts.environment)
            Issue.record("Expected rateLimited error")
        } catch let error as ProviderError {
            #expect(error == .rateLimited(retryAfter: 90))
            #expect(error.message.contains("90"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    // MARK: - Credential Parsing Precedence

    @Test("Credential resolution prefers dca: tokens and respects configDir, auth.json, credentials.json, keychain, and env")
    func credentialParsingPrecedence() async throws {
        // auth.json beats credentials.json and env vars
        let parts = TestEnvironment.make(
            now: now,
            environmentVariables: ["META_API_KEY": "LLM_0000000002"]
        )
        let dir = TestEnvironment.home.appendingPathComponent(".config/muse")
        parts.files.setFile(dir.appendingPathComponent("credentials.json"), #"{"token":"dca:test-fixture-creds-002"}"#)
        parts.files.setFile(dir.appendingPathComponent("auth.json"), #"{"auth":{"access_token":"dca:test-fixture-auth-001"}}"#)
        parts.keychain.setItem(service: MuseCodeCredentials.defaultKeychainService, secret: "dca:test-fixture-kc-003")

        let chosen = try #require(await MuseCodeCredentials.resolveCredential(for: museAccount(), in: parts.environment))
        #expect(chosen.token == "dca:test-fixture-auth-001")
        #expect(chosen.description == "MuseCodeCredential(token: <redacted>)")

        // When auth.json has LLM_ key and keychain has dca: token, dca: wins
        let mixedParts = TestEnvironment.make(now: now)
        mixedParts.files.setFile(dir.appendingPathComponent("auth.json"), #"{"api_key":"LLM_0000000003"}"#)
        mixedParts.keychain.setItem(service: MuseCodeCredentials.defaultKeychainService, secret: "dca:test-fixture-kc-wins-004")
        let preferred = try #require(await MuseCodeCredentials.resolveCredential(for: museAccount(), in: mixedParts.environment))
        #expect(preferred.token == "dca:test-fixture-kc-wins-004")

        // Custom configDir isolates lookup from default ~/.config/muse
        let customParts = TestEnvironment.make(now: now)
        customParts.files.setFile(dir.appendingPathComponent("auth.json"), #"{"token":"dca:test-fixture-default-005"}"#)
        customParts.files.setFile(
            TestEnvironment.home.appendingPathComponent("custom-muse/settings.json"),
            #"{"token":"dca:test-fixture-custom-006"}"#
        )
        let customAccount = museAccount(settings: [ProviderSettingKey.configDir: "~/custom-muse"])
        let customChosen = try #require(await MuseCodeCredentials.resolveCredential(for: customAccount, in: customParts.environment))
        #expect(customChosen.token == "dca:test-fixture-custom-006")
    }

    // MARK: - CLI Fallback (`muse usage`)

    @Test("CLI fallback parses both text and JSON output from `muse usage` when keychain is locked")
    func cliFallbackParsesTextAndJSON() async throws {
        // Case 1: Human-readable text output when keychain throws locked error
        let textParts = TestEnvironment.make(now: now)
        textParts.keychain.error = .needsAuthentication("Keychain locked")
        let museBin = URL(fileURLWithPath: "/opt/homebrew/bin/muse")
        textParts.processes.setTool("muse", at: museBin)
        textParts.processes.onRun(tool: "muse") { args, _ in
            #expect(args == ["usage"])
            let stdout = """
            Meta Muse Code Usage
            Tier: High
            5-hour window: 36% used (resets in 2h 15m)
            Weekly: 75% remaining · resets in 4d 6h
            Requests remaining: 82
            """
            return ProcessOutput(exitCode: 0, stdout: Data(stdout.utf8))
        }

        let textReading = try await provider.fetchUsage(for: museAccount(), in: textParts.environment)
        #expect(textReading.source == .cliBridge)
        #expect(textReading.planName == "High")
        #expect(textReading.windows.count == 2)
        #expect(abs(textReading.windows[0].usedFraction - 0.36) < 1e-6)
        #expect(textReading.windows[0].resetsAt == now.addingTimeInterval(2 * 3_600 + 15 * 60))
        #expect(abs(textReading.windows[1].usedFraction - 0.25) < 1e-6)
        #expect(textReading.windows[1].resetsAt == now.addingTimeInterval(4 * 86_400 + 6 * 3_600))
        #expect(textReading.facts == [UsageFact(label: "Requests remaining", value: "82")])

        // Case 2: JSON output from `muse usage`
        let jsonParts = TestEnvironment.make(now: now)
        jsonParts.processes.setTool("muse", at: museBin)
        jsonParts.processes.onRun(tool: "muse") { _, _ in
            let stdout = #"{"tier":"maximum_usage","subs_usage":{"used_percent":64,"reset_in_seconds":5400,"window_seconds":18000}}"#
            return ProcessOutput(exitCode: 0, stdout: Data(stdout.utf8))
        }
        let jsonReading = try await provider.fetchUsage(for: museAccount(), in: jsonParts.environment)
        #expect(jsonReading.source == .cliBridge)
        #expect(jsonReading.planName == "Maximum")
        #expect(jsonReading.windows.count == 1)
        #expect(abs(jsonReading.windows[0].usedFraction - 0.64) < 1e-6)
        #expect(jsonReading.windows[0].resetsAt == now.addingTimeInterval(5_400))
    }

    // MARK: - Local Session Log Fallback

    @Test("Local session log fallback aggregates 5h, today, weekly, reasoning_tokens, and models")
    func localSessionLogAggregationIncludesReasoningTokens() async throws {
        // Pin clock to 2026-10-12 18:00:00Z so 1h ago, 10h ago (same UTC day), and 3d ago are distinct buckets.
        let fixedNow = try #require(FlexibleDateParser.parse("2026-10-12T18:00:00Z"))
        let parts = TestEnvironment.make(now: fixedNow)
        let sessionsDir = TestEnvironment.home.appendingPathComponent(".local/share/muse/sessions")

        // JSONL with 1h-ago record (in 5h, today, week) and 10h-ago record (today, week — outside 5h)
        let jsonl = """
        {"timestamp":"2026-10-12T17:00:00Z","model":"meta-muse-code-large","usage":{"prompt_tokens":10000,"completion_tokens":5000,"reasoning_tokens":3000}}
        {"timestamp":"2026-10-12T08:00:00Z","model":"meta-muse-code-large","usage":{"prompt_tokens":20000,"completion_tokens":10000,"reasoning_tokens":2000}}
        """
        parts.files.setFile(sessionsDir.appendingPathComponent("session-1.jsonl"), jsonl, modified: fixedNow)

        // JSON session file with 3-days-ago record (week only)
        let jsonSession = """
        {
            "model": "meta-muse-code-fast",
            "messages": [
                {
                    "created_at": "2026-10-09T12:00:00Z",
                    "usage": {
                        "prompt_tokens": 40000,
                        "completion_tokens": 5000,
                        "reasoning_tokens": 5000
                    }
                }
            ]
        }
        """
        parts.files.setFile(sessionsDir.appendingPathComponent("session-2.json"), jsonSession, modified: fixedNow)

        let detection = await provider.detect(in: parts.environment)
        #expect(detection.isDetected)

        let reading = try await provider.fetchUsage(for: museAccount(), in: parts.environment)
        #expect(reading.source == .localCache)
        #expect(reading.windows.isEmpty)
        // 5h = 10k + 5k + 3k = 18k
        // Today = 18k + (20k + 10k + 2k) = 50k
        // Week = 50k + (40k + 5k + 5k) = 100k
        // Reasoning (week) = 3k + 2k + 5k = 10k
        let factMap = Dictionary(uniqueKeysWithValues: reading.facts.map { ($0.label, $0.value) })
        #expect(factMap["Last 5 hours"] == "18k tokens")
        #expect(factMap["Today"] == "50k tokens")
        #expect(factMap["This week"] == "100k tokens")
        #expect(factMap["Reasoning tokens"] == "10k tokens")
        #expect(factMap["Models"] == "meta-muse-code-fast, meta-muse-code-large")
    }

    // MARK: - Manual Tracking Fallback & Auto-Upgrade

    @Test("Manual tracking fallback works immediately when unauthenticated and upgrades automatically on sign-in")
    func manualFallbackAndAutoUpgrade() async throws {
        let parts = TestEnvironment.make(now: now)
        let detection = await provider.detect(in: parts.environment)
        #expect(detection.isDetected == false)

        // Fresh account with no manual windows yet -> clean default 5-hour & Weekly unentered reading
        let freshAccount = museAccount(settings: [ProviderSettingKey.planName: "Everyday"])
        let freshReading = try await provider.fetchUsage(for: freshAccount, in: parts.environment)
        #expect(freshReading.source == .manual)
        #expect(freshReading.planName == "Everyday")
        #expect(freshReading.windows.map(\.kind) == [.fiveHour, .weekly])
        #expect(freshReading.windows.allSatisfy { $0.reading == .missing })

        // Account with user-entered manual window -> mapped via ManualUsageMapper
        let entered = ManualWindow(
            title: "5-hour window",
            kind: .fiveHour,
            periodSeconds: 18_000,
            anchor: now.addingTimeInterval(10_800),
            usedPercent: 45,
            usedUpdatedAt: now.addingTimeInterval(-600),
            scheduleIsPlaceholder: false
        )
        let manualAccount = museAccount(settings: [ProviderSettingKey.planName: "Power"], manualWindows: [entered])
        let manualReading = try await provider.fetchUsage(for: manualAccount, in: parts.environment)
        #expect(manualReading.source == .manual)
        #expect(manualReading.planName == "Power")
        #expect(manualReading.windows.count == 1)
        #expect(abs(manualReading.windows[0].usedFraction - 0.45) < 1e-6)

        // The moment `muse login` writes auth.json, the exact same account upgrades automatically to live API!
        parts.files.setFile(
            TestEnvironment.home.appendingPathComponent(".config/muse/auth.json"),
            #"{"token":"dca:test-fixture-upgrade-001"}"#
        )
        parts.http.on("POST", urlContaining: "api.meta.ai/muse-code/key", status: 200, json: """
        {"auth_status":"authenticated","tier":"high_usage","subs_usage":{"used_percent":12,"reset_in_seconds":14400,"window_seconds":18000}}
        """)
        let upgraded = try await provider.fetchUsage(for: manualAccount, in: parts.environment)
        #expect(upgraded.source == .liveAPI)
        #expect(upgraded.planName == "High")
        #expect(abs(upgraded.windows[0].usedFraction - 0.12) < 1e-6)
    }

    // MARK: - Detection, Secrecy & Catalog/Serialization Round-Trip

    @Test("Keychain detection uses presence check without reading the secret into memory")
    func detectKeychainDoesNotReadSecret() async {
        let parts = TestEnvironment.make(now: now)
        parts.keychain.setItem(service: MuseCodeCredentials.defaultKeychainService, secret: "dca:test-fixture-secret-kc")
        let result = await provider.detect(in: parts.environment)
        #expect(result.isDetected)
        #expect(parts.keychain.lookupCount == 1)
        #expect(parts.keychain.secretReadCount == 0)
    }

    @Test("SecretRedactor masks dca: and LLM_ tokens while preserving user guidance labels")
    func secretRedactorMasksMuseTokens() {
        let leaked = "Authorization: Bearer dca:test_secret_token_999 and key LLM_test_secret_key_888"
        let redacted = SecretRedactor.redact(leaked)
        #expect(!redacted.contains("test_secret_token_999"))
        #expect(!redacted.contains("test_secret_key_888"))
        #expect(redacted.contains(SecretRedactor.mask))

        let guidance = MuseCodeMessages.llmKeyGuidance
        #expect(SecretRedactor.redact(guidance) == guidance)
    }

    @Test("ProviderKind.museCode catalog descriptor, discovery, and JSON serialization round-trip cleanly")
    func catalogAndSerializationRoundTrip() throws {
        let descriptor = ProviderCatalog.descriptor(for: .museCode)
        #expect(descriptor.displayName == "Muse Code")
        #expect(descriptor.vendor == "Meta")
        #expect(descriptor.tintHex == "#0668E1")
        #expect(descriptor.mark == .metaMuse)
        #expect(descriptor.usagePageURL == URL(string: "https://dev.meta.ai"))
        #expect(descriptor.isManuallyTracked == false)
        #expect(LiveProviders.registry().provider(for: .museCode) is MuseCodeProvider)

        let account = museAccount(settings: [ProviderSettingKey.configDir: "~/.config/muse", ProviderSettingKey.planName: "Power"])
        let encoded = try JSONEncoder().encode(account)
        let jsonText = String(decoding: encoded, as: UTF8.self)
        #expect(jsonText.contains("\"museCode\""))
        let decoded = try JSONDecoder().decode(AgentAccount.self, from: encoded)
        #expect(decoded == account)
        #expect(decoded.provider == .museCode)
    }

    @Test("Empty subs_usage object maps to idle 0% window and absurd reset_in_seconds is bounded safely")
    func emptySubsUsageAndBoundedResetOffsets() throws {
        let idlePayload = try JSONValue.parse(#"{"subs_usage":{}}"#)
        let idleReading = try MuseCodeAPI.mapReading(from: idlePayload, configuredPlan: nil, now: now, source: .liveAPI)
        #expect(idleReading.windows.count == 1)
        #expect(idleReading.windows[0].id == StandardWindow.fiveHour.id)
        #expect(idleReading.windows[0].usedFraction == 0)

        let hugePayload = try JSONValue.parse(#"{"auth_status":"authenticated","subs_usage":{"used_percent":40,"reset_in_seconds":1e18,"weekly_used_percent":10,"weekly_reset_in_seconds":1e18,"weekly_window_seconds":0}}"#)
        let reading = try MuseCodeAPI.mapReading(from: hugePayload, configuredPlan: nil, now: now, source: .liveAPI)
        #expect(reading.windows.count == 2)
        #expect(reading.windows[0].resetsAt == nil)
        #expect(reading.windows[1].resetsAt == nil)
        #expect(reading.windows[1].duration == MuseCodeAPI.defaultWeeklySeconds)
    }
}
