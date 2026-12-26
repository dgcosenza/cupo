import Foundation
import CryptoKit
import CommonCrypto
import os
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import CupoCore

/// Counts only. The log never includes a cookie, a key or a path.
private let geminiLog = Logger(subsystem: "net.fnxlabs.cupo", category: "provider")

/// The sentences the Gemini app reader shows. None of them contains a cookie, a key or a response body.
enum GeminiAppMessages {
    static var signedOut: String {
        String(localized: "Sign in at gemini.google.com in Chrome, then refresh.")
    }
    static var verification: String {
        String(localized: "Google asked for a browser check. Open gemini.google.com/usage in Chrome, then refresh.")
    }
    static var unavailable: String {
        String(localized: "Gemini’s usage page is temporarily unavailable.")
    }
    static var noWindows: String {
        String(localized: "This Google account reports no Gemini chat limits.")
    }
    static var unreadable: String {
        String(localized: "Gemini’s usage page sent a response Cupo could not read.")
    }
    static var cookieStoreUnreadable: String {
        String(localized: "Cupo could not read Chrome’s cookie store.")
    }
    static var chromeDataBlocked: String {
        String(localized: "macOS is blocking Cupo from Chrome’s data. Turn on Full Disk Access for Cupo in System Settings (if it is already on from an older build, remove it with − and add Cupo again), then refresh.")
    }
}

/// Chrome’s local cookie store, decrypted in memory for one request to gemini.google.com.
///
/// The Chrome Safe Storage keychain item is the key. Cookie values are not stored, logged or returned to the
/// interface. A profile that cannot be decrypted is skipped.
enum GeminiChromeSession {
    /// Keychain item that holds Chrome’s cookie key. The account name is Chrome’s own.
    static let keychainService = "Chrome Safe Storage"
    static let keychainAccount = "Chrome"
    private static let sqlite = URL(fileURLWithPath: "/usr/bin/sqlite3")
    private static let timeout: TimeInterval = 20

    /// One `Cookie` header per Chrome profile that has a usable Gemini session, Default first.
    static func cookieHeaders(in environment: ProviderEnvironment) async throws -> [String] {
        let databases = try cookieDatabases(in: environment)
        guard !databases.isEmpty else {
            geminiLog.debug("gemini.session dbs=0")
            throw ProviderError.needsAuthentication(GeminiAppMessages.signedOut)
        }
        let password: String?
        do {
            password = try await chromePassword(in: environment)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            geminiLog.error("gemini.session dbs=\(databases.count, privacy: .public) keychain=failed")
            throw error
        }
        guard let password else {
            geminiLog.debug("gemini.session dbs=\(databases.count, privacy: .public) keychain=missing")
            throw ProviderError.needsAuthentication(GeminiAppMessages.signedOut)
        }
        var headers: [String] = []
        for database in databases {
            let header = try await cookieHeader(database: database, password: password, in: environment)
            if !header.isEmpty {
                headers.append(header)
            }
        }
        let names = headers.map { $0.split(separator: ";").count }.reduce(0, +)
        geminiLog.debug("gemini.session dbs=\(databases.count, privacy: .public) keychain=ok names=\(names, privacy: .public)")
        return headers
    }

    /// Cookie databases of the Default profile and of `Profile N`, in path order.
    ///
    /// macOS system policy blocks a bundled app from opening Chrome’s folder until the user allows Full Disk Access.
    /// That denial is not a signed-out browser. The file abstraction remains for tests, whose stores are not files on disk.
    static func cookieDatabases(in environment: ProviderEnvironment) throws -> [URL] {
        let chrome = environment.home("Library", "Application Support", "Google", "Chrome")
        switch ChromeCookieFiles.list(in: chrome) {
        case .files(let listed) where !listed.isEmpty:
            return listed
        case .blocked:
            throw ProviderError.unavailable(GeminiAppMessages.chromeDataBlocked)
        case .files, .unavailable:
            break
        }
        guard let children = try? environment.files.contentsOfDirectory(at: chrome) else { return [] }
        return children.compactMap { child in
            let name = child.lastPathComponent
            guard Self.isProfileName(name) else { return nil }
            for relative in Self.cookieRelativePaths {
                let database = relative.reduce(child) { $0.appendingPathComponent($1) }
                if environment.files.fileExists(at: database) {
                    return database
                }
            }
            return nil
        }.sorted { $0.path < $1.path }
    }

    /// Relative paths inside a Chrome profile folder where Chromium keeps the cookie SQLite database.
    static let cookieRelativePaths: [[String]] = [
        ["Cookies"],
        ["Network", "Cookies"],
    ]

    /// `Default` or `Profile N`. A name with a separator is ignored so it cannot escape the Chrome folder.
    static func isProfileName(_ name: String) -> Bool {
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\"), name != ".", name != ".." else { return false }
        return name == "Default" || name.hasPrefix("Profile ")
    }

    // MARK: Reading the store

    /// The Chrome Safe Storage secret. A keychain failure is returned as itself, so a locked item is not reported
    /// as a signed-out browser.
    private static func chromePassword(in environment: ProviderEnvironment) async throws -> String? {
        let data = try await environment.keychain.genericPassword(service: keychainService, account: keychainAccount)
        guard let data, let password = String(data: data, encoding: .utf8), !password.isEmpty else { return nil }
        return password
    }

    /// The `Cookie` header for one database. Throws only when sqlite itself cannot be read. An empty header means
    /// this profile has no usable session.
    private static func cookieHeader(database: URL, password: String, in environment: ProviderEnvironment) async throws -> String {
        var output = try await runSQLite(database: database, immutable: false, in: environment)
        if output.exitCode != 0 {
            // Chrome may checkpoint WAL while copying; retry snapshot copy up to twice with a brief backoff.
            for attempt in 0..<2 {
                if attempt > 0 {
                    try await Task.sleep(for: .milliseconds(150))
                }
                guard let snapshot = try? copyDatabaseSnapshot(database) else {
                    break
                }
                defer { try? FileManager.default.removeItem(at: snapshot.directory) }
                output = try await runSQLite(
                    database: snapshot.database,
                    immutable: !snapshot.hasWAL,
                    in: environment
                )
                if output.exitCode == 0 {
                    break
                }
            }
        }
        guard output.exitCode == 0 else {
            throw ProviderError.invalidResponse(GeminiAppMessages.cookieStoreUnreadable)
        }
        var cookies: [String: (rank: Int, value: String)] = [:]
        for line in output.stdoutString.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 3, let blob = Data(hex: String(fields[2])) else { continue }
            let host = String(fields[0])
            let name = String(fields[1])
            guard let value = ChromeCookieCrypto.open(blob: blob, password: password, host: host),
                  cookieNameIsSafe(name), !value.contains(";"), !value.contains("\n"), !value.contains("\r") else {
                continue
            }
            let rank = host.contains("gemini") ? 0 : 1
            if let existing = cookies[name], existing.rank <= rank { continue }
            cookies[name] = (rank, value)
        }
        return cookies.keys.sorted().compactMap { name in
            cookies[name].map { "\(name)=\($0.value)" }
        }.joined(separator: "; ")
    }

    private static func runSQLite(
        database: URL,
        immutable: Bool,
        in environment: ProviderEnvironment
    ) async throws -> ProcessOutput {
        do {
            return try await environment.processes.run(
                executable: sqlite,
                arguments: [
                    "-readonly", "-batch", "-noheader", "-separator", "\t",
                    "-cmd", ".timeout 2000",
                    databaseURI(database, immutable: immutable), query,
                ],
                stdin: nil,
                timeout: timeout
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ProviderError.invalidResponse(GeminiAppMessages.cookieStoreUnreadable)
        }
    }

    struct DatabaseSnapshot {
        let directory: URL
        let database: URL
        let hasWAL: Bool
    }

    /// Copies a locked SQLite cookie database (plus WAL/SHM siblings when present) into a fresh private 0700 temp folder
    /// using `O_CREAT | O_EXCL | O_NOFOLLOW` with mode `0600` from byte zero so read-only queries succeed without exposing
    /// cookie bytes or following symlinks. Never writes to Chrome’s profile folder.
    static func copyDatabaseSnapshot(_ database: URL) throws -> DatabaseSnapshot? {
        let fm = FileManager.default
        guard fm.isReadableFile(atPath: database.path) else { return nil }
        let directory = fm.temporaryDirectory.appendingPathComponent(
            "cupo-cookies-\(UUID().uuidString)",
            isDirectory: true
        )
        try fm.createDirectory(
            at: directory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        do {
            let copied = directory.appendingPathComponent("Cookies")
            try copyFilePrivately(from: database, to: copied)
            var hasWAL = false
            for suffix in ["-wal", "-shm"] {
                let sibling = URL(fileURLWithPath: database.path + suffix)
                if fm.isReadableFile(atPath: sibling.path) {
                    let dest = URL(fileURLWithPath: copied.path + suffix)
                    if (try? copyFilePrivately(from: sibling, to: dest)) != nil, suffix == "-wal" {
                        hasWAL = true
                    }
                }
            }
            return DatabaseSnapshot(directory: directory, database: copied, hasWAL: hasWAL)
        } catch {
            try? fm.removeItem(at: directory)
            throw error
        }
    }

    /// Streams bytes from `source` into a brand-new `0600` regular file at `destination` (`O_CREAT | O_EXCL | O_NOFOLLOW`).
    private static func copyFilePrivately(from source: URL, to destination: URL) throws {
        let srcFD = source.path.withCString { cPath in
            open(cPath, O_RDONLY)
        }
        guard srcFD >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
        }
        defer { close(srcFD) }

        let dstFD = destination.path.withCString { cPath in
            open(cPath, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        }
        guard dstFD >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EACCES)
        }
        defer { close(dstFD) }

        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let bytesRead: Int = buffer.withUnsafeMutableBytes { raw in
                guard let base = raw.baseAddress else { return 0 }
                #if canImport(Darwin)
                return Darwin.read(srcFD, base, raw.count)
                #elseif canImport(Glibc)
                return Glibc.read(srcFD, base, raw.count)
                #endif
            }
            if bytesRead < 0 {
                if errno == EINTR { continue }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            if bytesRead == 0 {
                break
            }
            var offset = 0
            while offset < bytesRead {
                let bytesWritten: Int = buffer.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress else { return 0 }
                    #if canImport(Darwin)
                    return Darwin.write(dstFD, base.advanced(by: offset), bytesRead - offset)
                    #elseif canImport(Glibc)
                    return Glibc.write(dstFD, base.advanced(by: offset), bytesRead - offset)
                    #endif
                }
                if bytesWritten < 0 {
                    if errno == EINTR { continue }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                if bytesWritten == 0 {
                    throw POSIXError(.EIO)
                }
                offset += bytesWritten
            }
        }
        guard fchmod(dstFD, mode_t(0o600)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EPERM)
        }
    }

    /// `file:` URI sqlite opens read-only. Spaces in `Profile 1` are percent-encoded.
    private static func databaseURI(_ database: URL, immutable: Bool = false) -> String {
        database.absoluteURL.absoluteString + (immutable ? "?mode=ro&immutable=1" : "?mode=ro")
    }

    /// The columns Cupo needs. The plaintext `value` column is not selected.
    private static let query = """
    SELECT host_key, name, hex(encrypted_value) FROM cookies \
    WHERE host_key IN ('.google.com', 'google.com', 'gemini.google.com', '.gemini.google.com') \
    AND encrypted_value IS NOT NULL AND length(encrypted_value) > 3
    """

    /// A cookie name is a single token. A name with a space, a quote or a separator is ignored.
    private static func cookieNameIsSafe(_ name: String) -> Bool {
        !name.isEmpty && name.unicodeScalars.allSatisfy { scalar in
            let value = scalar.value
            return (value >= 33 && value <= 126) && scalar != ";" && scalar != "," && scalar != "\\" && scalar != "\""
        }
    }
}

/// Chrome’s `v10` cookie encryption: PBKDF2-HMAC-SHA1 and AES-128-CBC, with the domain hash Chrome prepends.
enum ChromeCookieCrypto {
    private static let prefix = Data("v10".utf8)
    private static let salt = Data("saltysalt".utf8)
    private static let iterations: UInt32 = 1003
    private static let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128)

    /// The cookie text inside `blob`, or `nil` when the blob is not a Chrome cookie this key can open.
    static func open(blob: Data, password: String, host: String) -> String? {
        guard blob.starts(with: prefix), let key = deriveKey(password) else { return nil }
        guard let plain = crypt(CCOperation(kCCDecrypt), key: key, data: Data(blob.dropFirst(prefix.count))) else {
            return nil
        }
        let cookie = stripDomainHash(plain, host: host)
        guard let text = String(data: cookie, encoding: .utf8), isCookieText(text) else { return nil }
        return text
    }

    /// Encrypts `plaintext` the way Chrome encrypts a cookie for `host`, including the domain hash. Tests use this.
    static func seal(plaintext: String, password: String, host: String) -> Data? {
        guard let key = deriveKey(password) else { return nil }
        var body = Data(SHA256.hash(data: Data(host.utf8)))
        body.append(Data(plaintext.utf8))
        guard let cipher = crypt(CCOperation(kCCEncrypt), key: key, data: body) else { return nil }
        return prefix + cipher
    }

    /// Drops the SHA-256 of `host` when Chrome prepended it. A cookie that is already text is left as it is.
    private static func stripDomainHash(_ plain: Data, host: String) -> Data {
        let digest = Data(SHA256.hash(data: Data(host.utf8)))
        if plain.starts(with: digest) {
            return plain.dropFirst(digest.count)
        }
        return plain
    }

    /// Cookie values are printable ASCII. A binary result is not used.
    private static func isCookieText(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (32...126).contains($0.value) }
    }

    private static func deriveKey(_ password: String) -> Data? {
        let passwordData = Data(password.utf8)
        var key = Data(count: kCCKeySizeAES128)
        let status = key.withUnsafeMutableBytes { keyBytes in
            passwordData.withUnsafeBytes { passwordBytes in
                salt.withUnsafeBytes { saltBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.bindMemory(to: Int8.self).baseAddress,
                        passwordData.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                        iterations,
                        keyBytes.bindMemory(to: UInt8.self).baseAddress,
                        kCCKeySizeAES128
                    )
                }
            }
        }
        return status == kCCSuccess ? key : nil
    }

    private static func crypt(_ operation: CCOperation, key: Data, data: Data) -> Data? {
        let capacity = data.count + kCCBlockSizeAES128
        var output = Data(count: capacity)
        var moved = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            data.withUnsafeBytes { dataBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            operation,
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBytes.baseAddress, key.count,
                            ivBytes.baseAddress,
                            dataBytes.baseAddress, data.count,
                            outputBytes.baseAddress, capacity,
                            &moved
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess, moved > 0, moved <= capacity else { return nil }
        return Data(output.prefix(moved))
    }
}

/// The Chrome cookie files found by reading directory names, without asking FileManager to build a URL for every child.
private enum ChromeCookieFiles {
    enum Listing {
        case files([URL])
        /// macOS system policy refused the directory (EPERM or EACCES).
        case blocked
        /// The directory is missing or could not be opened for another reason.
        case unavailable
    }

    /// Cookie files in `chrome`. `blocked` when macOS refuses the app access to Chrome’s data.
    static func list(in chrome: URL) -> Listing {
        guard let dir = opendir(chrome.path) else {
            let code = errno
            if code == EPERM || code == EACCES {
                geminiLog.error("gemini.session posix=open errno=\(code, privacy: .public)")
                return .blocked
            }
            return .unavailable
        }
        defer { closedir(dir) }
        var databases: [URL] = []
        while let entry = readdir(dir) {
            let name = entryName(entry)
            guard GeminiChromeSession.isProfileName(name) else { continue }
            let profile = chrome.appendingPathComponent(name, isDirectory: true)
            for relative in GeminiChromeSession.cookieRelativePaths {
                let database = relative.reduce(profile) { $0.appendingPathComponent($1) }
                if isRegularFile(database) {
                    databases.append(database)
                    break
                }
            }
        }
        if databases.isEmpty {
            geminiLog.debug("gemini.session posix=ok files=0")
        }
        return .files(databases.sorted { $0.path < $1.path })
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        var info = stat()
        return url.path.withCString { stat($0, &info) } == 0 && (info.st_mode & S_IFMT) == S_IFREG
    }

    private static func entryName(_ entry: UnsafeMutablePointer<dirent>) -> String {
        var copy = entry.pointee
        let length = Int(copy.d_namlen)
        return withUnsafePointer(to: &copy.d_name) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: length + 1) {
                String(cString: $0)
            }
        }
    }
}

private extension Data {
    /// Decodes even-length hexadecimal. `nil` when a character is not a hex digit.
    init?(hex: String) {
        let text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count.isMultiple(of: 2), !text.isEmpty else { return nil }
        var data = Data()
        data.reserveCapacity(text.count / 2)
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            guard let byte = UInt8(text[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        self = data
    }
}
