import Foundation
import Testing
import CupoCore
import CupoTestSupport
@testable import CupoProviders

/// The Gemini app provider over the fakes: detection, the Usage page parser, and the Chrome session it sends.
///
/// Cookie values in these tests are fixtures. A failure message must not contain one.
@Suite struct GeminiAppProviderTests {
    private let provider = GeminiAppProvider()
    private let password = "cupo-test-key"
    private let cookieValue = "sapisid-test"
    private let fiveHourReset = "2026-12-14T06:01:12Z"
    private let weeklyReset = "2026-12-20T13:23:14Z"

    /// Runs `operation` and returns the error it throws, or `nil` when it returns normally.
    private func thrownError<T>(_ operation: () async throws -> T) async -> (any Error)? {
        do {
            _ = try await operation()
            return nil
        } catch {
            return error
        }
    }

    // MARK: Identity and detection

    @Test func kindIsGeminiApp() {
        #expect(provider.kind == .geminiApp)
    }

    @Test func theAppInApplicationsIsFound() async {
        let parts = TestEnvironment.make()
        parts.files.setFile(URL(fileURLWithPath: "/Applications/Gemini.app/Contents/Info.plist"), "")
        let detection = await provider.detect(in: parts.environment)
        #expect(detection == .found("The Gemini app is installed on this Mac."))
        #expect(detection.isDetected)
    }

    @Test func theAppInTheUserApplicationsFolderIsFound() async {
        let parts = TestEnvironment.make()
        parts.files.setFile(URL(fileURLWithPath: "/Users/tester/Applications/Gemini.app/Contents/Info.plist"), "")
        let detection = await provider.detect(in: parts.environment)
        #expect(detection == .found("The Gemini app is installed on this Mac."))
    }

    @Test func withoutTheAppDetectionReportsItNotFound() async {
        let parts = TestEnvironment.make()
        parts.files.setFile(URL(fileURLWithPath: "/Applications/Gemini Helper.app/Contents/Info.plist"), "")
        let detection = await provider.detect(in: parts.environment)
        #expect(detection == .notFound("The Gemini app was not found on this Mac."))
        #expect(!detection.isDetected)
    }

    @Test func detectionMakesNoRequestAndLaunchesNothing() async {
        let parts = TestEnvironment.make()
        _ = await provider.detect(in: parts.environment)
        #expect(parts.http.requests.isEmpty)
        #expect(parts.processes.invocations.isEmpty)
        #expect(parts.keychain.lookupCount == 0)
    }

    // MARK: Parser

    @Test func theUsagePageMapsBothChatWindowsAndIgnoresOverage() throws {
        let outcome = GeminiWebUsage.classifyBody(Data(usageBody().utf8))
        guard case .reading(let reading) = outcome else {
            Issue.record("Expected a reading, got \(outcome)")
            return
        }
        #expect(reading.source == .liveAPI)
        #expect(reading.planName == "Pro")
        #expect(reading.accountLabel == nil)
        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(reading.windows.map(\.usedFraction) == [0.25, 0.8])
        #expect(reading.windows.map(\.resetsAt) == [
            FlexibleDateParser.parse(fiveHourReset),
            FlexibleDateParser.parse(weeklyReset),
        ])
        let rendered = String(describing: reading)
        #expect(!rendered.contains("person@example.com"))
        #expect(!rendered.contains("secret-cookie-value"))
    }

    @Test func aPercentageAboveOneIsReadAsAPercent() throws {
        let outcome = GeminiWebUsage.classifyBody(Data(usageBody(five: 25, weekly: 80).utf8))
        guard case .reading(let reading) = outcome else {
            Issue.record("Expected a reading")
            return
        }
        #expect(reading.windows.map(\.usedFraction) == [0.25, 0.8])
    }

    @Test func tierTwoMapsToUltraPlan() throws {
        let outcome = GeminiWebUsage.classifyBody(Data(usageBody(tier: "TIER2").utf8))
        guard case .reading(let reading) = outcome else {
            Issue.record("Expected a reading")
            return
        }
        #expect(reading.planName == "Ultra")
    }

    @Test func aDeniedAccountTriesTheNextPrefix() {
        let body = """
        [{"data":{"viewer":{"if_can_see_usage_limits":null}},"errors":[{"path":["viewer","if_can_see_usage_limits"],"extensions":{"status":{"code":7}}}]}]
        """
        #expect(GeminiWebUsage.classifyBody(Data(body.utf8)) == .nextAccount)
    }

    @Test func anHTMLPageIsSignedOut() {
        let response = HTTPResponse(status: 200, body: Data("<html>sign in</html>".utf8))
        #expect(GeminiWebUsage.classify(response) == .signedOut)
    }

    @Test func aBrowserCheckIsNotTriedAgain() {
        let response = HTTPResponse(status: 302, headers: ["location": "https://www.google.com/sorry/index"], body: Data())
        #expect(GeminiWebUsage.classify(response) == .verification)
    }

    @Test func retryAfterOn429And503BecomesRateLimited() {
        let now = TestEnvironment.referenceNow
        let limited429 = HTTPResponse(status: 429, headers: ["retry-after": "120"], body: Data())
        #expect(GeminiWebUsage.classify(limited429, now: now) == .rateLimited(120))
        let limited503 = HTTPResponse(status: 503, headers: ["retry-after": "60"], body: Data())
        #expect(GeminiWebUsage.classify(limited503, now: now) == .rateLimited(60))
        let plain503 = HTTPResponse(status: 503, body: Data())
        #expect(GeminiWebUsage.classify(plain503, now: now) == .temporarilyUnavailable)
    }

    // MARK: Fetch

    @Test func withoutChromeTheReadingAsksForASignInAndSendsNothing() async throws {
        let parts = TestEnvironment.make()
        let error = await thrownError {
            try await provider.fetchUsage(for: AgentAccount(name: "Gemini", provider: .geminiApp), in: parts.environment)
        }
        let providerError = try #require(error as? ProviderError)
        #expect(providerError == .needsAuthentication(GeminiAppMessages.signedOut))
        #expect(parts.http.requests.isEmpty)
        #expect(parts.keychain.lookupCount == 0)
        #expect(!providerError.message.contains(cookieValue))
    }

    @Test func aChromeSessionBecomesTheTwoChatWindows() async throws {
        let parts = try installChrome()
        parts.http.on(urlContaining: "executeQuery", status: 200, json: usageBody())

        let reading = try await provider.fetchUsage(for: AgentAccount(name: "Gemini", provider: .geminiApp), in: parts.environment)

        #expect(reading.windows.map(\.usedFraction) == [0.25, 0.8])
        #expect(reading.planName == "Pro")
        #expect(reading.accountLabel == nil)
        let request = try #require(parts.http.requests.first)
        #expect(request.url.host == "gemini.google.com")
        #expect(request.headers["Cookie"] == "SAPISID=\(cookieValue)")
        #expect(request.headers["Referer"] == "https://gemini.google.com/usage")
        #expect(request.url.absoluteString.contains("/u/") == false)
        let sqlite = try #require(parts.processes.invocations.first { $0.executable.lastPathComponent == "sqlite3" })
        #expect(sqlite.arguments.contains("-readonly"))
        #expect(sqlite.arguments.joined(separator: " ").contains("hex(encrypted_value)"))
        #expect(!sqlite.arguments.joined(separator: " ").contains(cookieValue))
        #expect(!sqlite.arguments.joined(separator: " ").contains(password))
    }

    @Test func networkSubfolderCookieLayoutIsAlsoSupported() async throws {
        let parts = try installChrome(relativePath: "Library/Application Support/Google/Chrome/Profile 1/Network/Cookies")
        parts.http.on(urlContaining: "executeQuery", status: 200, json: usageBody())

        let reading = try await provider.fetchUsage(for: AgentAccount(name: "Gemini", provider: .geminiApp), in: parts.environment)

        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
    }

    @Test func aDeniedDefaultAccountUsesTheNextPrefix() async throws {
        let parts = try installChrome()
        let denial = """
        [{"data":{"viewer":{"if_can_see_usage_limits":null}},"errors":[{"path":["viewer","if_can_see_usage_limits"],"extensions":{"status":{"code":16}}}]}]
        """
        parts.http.on(urlContaining: "executeQuery") { request in
            if request.url.path.contains("/u/1/") {
                return HTTPResponse(status: 200, body: Data(self.usageBody().utf8))
            }
            return HTTPResponse(status: 200, body: Data(denial.utf8))
        }

        let reading = try await provider.fetchUsage(for: AgentAccount(name: "Gemini", provider: .geminiApp), in: parts.environment)

        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        #expect(parts.http.requests.count == 2)
        #expect(parts.http.requests[1].url.path.contains("/u/1/"))
    }

    @Test func aWrongChromeKeyDoesNotSendTheCookieOrNameIt() async throws {
        let parts = try installChrome()
        parts.keychain.setItem(service: GeminiChromeSession.keychainService,
                               account: GeminiChromeSession.keychainAccount,
                               secret: "different-key")
        let error = await thrownError {
            try await provider.fetchUsage(for: AgentAccount(name: "Gemini", provider: .geminiApp), in: parts.environment)
        }
        let providerError = try #require(error as? ProviderError)
        #expect(providerError == .needsAuthentication(GeminiAppMessages.signedOut))
        #expect(parts.http.requests.isEmpty)
        #expect(!providerError.message.contains(cookieValue))
        #expect(!providerError.message.contains(password))
        #expect(!providerError.message.contains("different-key"))
    }

    @Test func aServerFailureDoesNotRepeatTheCookie() async throws {
        let parts = try installChrome()
        parts.http.on(urlContaining: "executeQuery", status: 503, json: "{\"cookie\":\"\(cookieValue)\"}")
        let error = await thrownError {
            try await provider.fetchUsage(for: AgentAccount(name: "Gemini", provider: .geminiApp), in: parts.environment)
        }
        let providerError = try #require(error as? ProviderError)
        #expect(providerError == .network(GeminiAppMessages.unavailable))
        #expect(!providerError.message.contains(cookieValue))
    }

    @Test func storedSettingsDoNotChangeTheRequest() async throws {
        let parts = try installChrome()
        parts.http.on(urlContaining: "executeQuery", status: 200, json: usageBody())
        let plain = AgentAccount(name: "Gemini", provider: .geminiApp)
        let configured = AgentAccount(name: "Gemini", provider: .geminiApp,
                                      settings: ["homePath": "~/.gemini", "cliPath": "/usr/local/bin/gemini"])
        _ = try await provider.fetchUsage(for: plain, in: parts.environment)
        _ = try await provider.fetchUsage(for: configured, in: parts.environment)
        #expect(parts.http.requests[0].url == parts.http.requests[1].url)
    }

    @Test func aLockedOnDiskCookieStoreRetriesViaSnapshotCopy() async throws {
        let fm = FileManager.default
        let tempHome = fm.temporaryDirectory.appendingPathComponent("cupo-gemini-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempHome) }
        let defaultProfile = tempHome.appendingPathComponent("Library/Application Support/Google/Chrome/Default", isDirectory: true)
        try fm.createDirectory(at: defaultProfile, withIntermediateDirectories: true)
        let dbURL = defaultProfile.appendingPathComponent("Cookies")
        try Data("sqlite-fixture".utf8).write(to: dbURL)

        let parts = TestEnvironment.make()
        let environment = ProviderEnvironment(
            http: parts.http,
            files: parts.files,
            keychain: parts.keychain,
            processes: parts.processes,
            homeDirectory: tempHome,
            now: { parts.clock.now }
        )
        let blob = try #require(ChromeCookieCrypto.seal(plaintext: cookieValue, password: password, host: ".google.com"))
        let hex = blob.map { String(format: "%02X", $0) }.joined()
        parts.keychain.setItem(service: GeminiChromeSession.keychainService,
                               account: GeminiChromeSession.keychainAccount,
                               secret: password)
        parts.http.on(urlContaining: "executeQuery", status: 200, json: usageBody())

        let line = Data(".google.com\tSAPISID\t\(hex)\n".utf8)
        let lockError = Data("Error: database is locked\n".utf8)
        parts.processes.onRun(tool: "sqlite3") { args, _ in
            if args.contains(where: { $0.contains("immutable=1") }) {
                return ProcessOutput(exitCode: 0, stdout: line)
            }
            return ProcessOutput(exitCode: 5, stderr: lockError)
        }

        let reading = try await provider.fetchUsage(for: AgentAccount(name: "Gemini", provider: .geminiApp), in: environment)
        #expect(reading.windows.map(\.id) == ["five_hour", "weekly"])
        let sqliteCalls = parts.processes.invocations.filter { $0.executable.lastPathComponent == "sqlite3" }
        #expect(sqliteCalls.count == 2)
        #expect(sqliteCalls[1].arguments.contains(where: { $0.contains("immutable=1") }))
    }

    @Test func databaseSnapshotUsesPrivate0700DirAnd0600FilesAndDropsCRCookies() async throws {
        let fm = FileManager.default
        let tempHome = fm.temporaryDirectory.appendingPathComponent("cupo-gemini-perm-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempHome) }
        try fm.createDirectory(at: tempHome, withIntermediateDirectories: true)
        let dbURL = tempHome.appendingPathComponent("Cookies")
        let walURL = URL(fileURLWithPath: dbURL.path + "-wal")
        try Data("sqlite-body".utf8).write(to: dbURL)
        try Data("wal-body".utf8).write(to: walURL)

        let snapshot = try #require(try GeminiChromeSession.copyDatabaseSnapshot(dbURL))
        defer { try? fm.removeItem(at: snapshot.directory) }
        #expect(snapshot.hasWAL)

        let dirPerms = try fm.attributesOfItem(atPath: snapshot.directory.path)[.posixPermissions] as? Int
        let dbPerms = try fm.attributesOfItem(atPath: snapshot.database.path)[.posixPermissions] as? Int
        let walPerms = try fm.attributesOfItem(atPath: snapshot.database.path + "-wal")[.posixPermissions] as? Int
        #expect(dirPerms == 0o700)
        #expect(dbPerms == 0o600)
        #expect(walPerms == 0o600)

        // Cookie values containing CR (\r) must be rejected to prevent header injection.
        let parts = TestEnvironment.make()
        let badBlob = try #require(ChromeCookieCrypto.seal(plaintext: "abc\rX-Evil: 1", password: password, host: ".google.com"))
        let goodBlob = try #require(ChromeCookieCrypto.seal(plaintext: cookieValue, password: password, host: ".google.com"))
        let badHex = badBlob.map { String(format: "%02X", $0) }.joined()
        let goodHex = goodBlob.map { String(format: "%02X", $0) }.joined()
        parts.files.setFile(TestEnvironment.home.appendingPathComponent("Library/Application Support/Google/Chrome/Default/Cookies"), "db")
        parts.keychain.setItem(service: GeminiChromeSession.keychainService, account: GeminiChromeSession.keychainAccount, secret: password)
        let stdout = Data(".google.com\tBAD\t\(badHex)\n.google.com\tSAPISID\t\(goodHex)\n".utf8)
        parts.processes.onRun(tool: "sqlite3") { _, _ in ProcessOutput(exitCode: 0, stdout: stdout) }
        parts.http.on(urlContaining: "executeQuery", status: 200, json: usageBody())

        _ = try await provider.fetchUsage(for: AgentAccount(name: "Gemini", provider: .geminiApp), in: parts.environment)
        let request = try #require(parts.http.requests.first)
        #expect(request.headers["Cookie"] == "SAPISID=\(cookieValue)")
    }

    @Test func sealingACookieRoundTripsWithoutKeepingThePasswordInTheText() throws {
        let blob = try #require(ChromeCookieCrypto.seal(plaintext: cookieValue, password: password, host: ".google.com"))
        let opened = ChromeCookieCrypto.open(blob: blob, password: password, host: ".google.com")
        #expect(opened == cookieValue)
        #expect(ChromeCookieCrypto.open(blob: blob, password: "nope", host: ".google.com") == nil)
        #expect(!blob.map { String(format: "%02x", $0) }.joined().contains(cookieValue))
    }

    // MARK: Fixtures

    /// A Chrome cookie store whose one cookie decrypts to `cookieValue`.
    private func installChrome(
        relativePath: String = "Library/Application Support/Google/Chrome/Default/Cookies"
    ) throws -> TestParts {
        let parts = TestEnvironment.make()
        let blob = try #require(ChromeCookieCrypto.seal(plaintext: cookieValue, password: password, host: ".google.com"))
        let hex = blob.map { String(format: "%02X", $0) }.joined()
        let database = TestEnvironment.home.appendingPathComponent(relativePath)
        parts.files.setFile(database, "cookie-store")
        parts.keychain.setItem(service: GeminiChromeSession.keychainService,
                               account: GeminiChromeSession.keychainAccount,
                               secret: password)
        let line = Data(".google.com\tSAPISID\t\(hex)\n".utf8)
        parts.processes.onRun(tool: "sqlite3") { _, _ in
            ProcessOutput(exitCode: 0, stdout: line)
        }
        return parts
    }

    /// A Usage page body. `accountEmail` and `secret-cookie-value` must not be copied into the reading.
    private func usageBody(five: Double = 0.25, weekly: Double = 0.8, tier: String = "TIER1") -> String {
        """
        )]}'
        [{"data":{"viewer":{"if_can_see_usage_limits":{"rpcs":{"getUsageInfo":{"subscriptionTier":"\(tier)","pools":[{"poolType":"GXU_FIVE_HOURLY","percentageUsed":\(five),"gxu":{"windowRefreshesAt":"\(fiveHourReset)"}},{"poolType":"GXU_WEEKLY","percentageUsed":\(weekly),"gxu":{"windowRefreshesAt":"\(weeklyReset)"}},{"poolType":"OVERAGE_CREDITS","percentageUsed":0.5}]}}},"accountEmail":"person@example.com","secret-cookie-value":"secret-cookie-value"}}}]
        """
    }
}
