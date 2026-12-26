//! Injectable provider environment traits (`HttpClient`, `SecretStore`, `FileAccess`,
//! `ProcessRunner`, `Clock`), hardened live implementations, and offline test fakes.

use std::collections::BTreeMap;
use std::fmt;
use std::fs::{self, File};
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::Arc;
use std::time::Duration;

use async_trait::async_trait;
use chrono::{DateTime, Utc};
use tokio::io::{AsyncBufReadExt, AsyncRead, AsyncReadExt, AsyncWriteExt, BufReader};
use tokio::process::Command;
use url::Url;
use zeroize::{Zeroize, Zeroizing};

use cupo_core::models::ProviderError;
use cupo_core::redactor::SecretRedactor;

use crate::money::parse_retry_after;

/// In-memory secret value that zeroes its buffer on drop and NEVER prints its content in Debug/Display.
#[derive(Clone, PartialEq, Eq)]
pub struct SecretString(Zeroizing<String>);

impl SecretString {
    pub fn new(value: impl Into<String>) -> Self {
        Self(Zeroizing::new(value.into()))
    }

    pub fn expose(&self) -> &str {
        self.0.as_str()
    }

    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }
}

impl Drop for SecretString {
    fn drop(&mut self) {
        self.0.zeroize();
    }
}

impl fmt::Debug for SecretString {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("SecretString([REDACTED])")
    }
}

impl fmt::Display for SecretString {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("[REDACTED]")
    }
}

/// Outbound HTTP request descriptor.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HttpRequest {
    pub method: String,
    pub url: String,
    pub headers: BTreeMap<String, String>,
    pub body: Option<Vec<u8>>,
}

impl HttpRequest {
    pub fn get(url: impl Into<String>, headers: BTreeMap<String, String>) -> Self {
        Self {
            method: "GET".to_string(),
            url: url.into(),
            headers,
            body: None,
        }
    }

    pub fn post(url: impl Into<String>, headers: BTreeMap<String, String>, body: Vec<u8>) -> Self {
        Self {
            method: "POST".to_string(),
            url: url.into(),
            headers,
            body: Some(body),
        }
    }
}

/// Inbound HTTP response.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HttpResponse {
    pub status: u16,
    pub headers: BTreeMap<String, String>,
    pub body: Vec<u8>,
}

impl HttpResponse {
    pub fn header(&self, name: &str) -> Option<&str> {
        let lower = name.to_ascii_lowercase();
        self.headers
            .iter()
            .find(|(k, _)| k.to_ascii_lowercase() == lower)
            .map(|(_, v)| v.as_str())
    }

    pub fn retry_after(&self, now: DateTime<Utc>) -> Option<f64> {
        let raw = self.header("retry-after")?;
        parse_retry_after(raw, now)
    }
}

/// Injectable HTTP transport.
#[async_trait]
pub trait HttpClient: Send + Sync {
    async fn send(&self, request: HttpRequest) -> Result<HttpResponse, ProviderError>;
}

/// Validates that a URL is HTTPS (or HTTP strictly on loopback localhost/127.0.0.1/::1 when allowed).
pub fn validate_outbound_url(raw: &str, allow_localhost_http: bool) -> Result<Url, ProviderError> {
    let parsed = Url::parse(raw)
        .map_err(|_| ProviderError::InvalidResponse("Invalid outbound request URL.".into()))?;
    if !parsed.username().is_empty() || parsed.password().is_some() {
        return Err(ProviderError::InvalidResponse(
            "Outbound URL must not embed credentials.".into(),
        ));
    }
    let host = parsed
        .host_str()
        .filter(|h| !h.is_empty())
        .ok_or_else(|| ProviderError::InvalidResponse("Outbound URL has no host.".into()))?;
    match parsed.scheme() {
        "https" => Ok(parsed),
        "http" if allow_localhost_http && is_loopback_host(host) => Ok(parsed),
        _ => Err(ProviderError::InvalidResponse(
            "Cupo requires HTTPS for provider requests.".into(),
        )),
    }
}

pub fn is_loopback_host(host: &str) -> bool {
    matches!(
        host.to_ascii_lowercase().as_str(),
        "localhost" | "127.0.0.1" | "[::1]" | "::1"
    )
}

/// Production HTTP client:
/// - Refuses ALL redirects (`Policy::none()`) so credentials can never leak across origins
/// - Disables cookies (`cookie_store(false)`)
/// - Enforces HTTPS + no embedded credentials
pub struct ReqwestHttpClient {
    client: reqwest::Client,
}

impl ReqwestHttpClient {
    const MAX_RESPONSE_BYTES: usize = 16 << 20;

    pub fn new() -> Result<Self, ProviderError> {
        // Note: `reqwest`'s `cookies` feature is disabled at compile time (zero cookie jar),
        // and `Policy::none()` refuses every redirect so credentials can never cross origins.
        let client = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(30))
            .connect_timeout(Duration::from_secs(15))
            .build()
            .map_err(|e| {
                ProviderError::Network(format!("HTTP client initialization failed: {e}"))
            })?;
        Ok(Self { client })
    }
}

#[async_trait]
impl HttpClient for ReqwestHttpClient {
    async fn send(&self, request: HttpRequest) -> Result<HttpResponse, ProviderError> {
        let url = validate_outbound_url(&request.url, true)?;
        let method = reqwest::Method::from_bytes(request.method.as_bytes())
            .map_err(|_| ProviderError::InvalidResponse("Unsupported HTTP method.".into()))?;

        let mut builder = self.client.request(method, url);
        for (k, v) in &request.headers {
            builder = builder.header(k.as_str(), v.as_str());
        }
        if let Some(body) = request.body {
            builder = builder.body(body);
        }

        let mut resp = builder.send().await.map_err(|_| {
            ProviderError::Network("Could not reach the provider right now.".into())
        })?;

        if resp
            .content_length()
            .is_some_and(|len| len > Self::MAX_RESPONSE_BYTES as u64)
        {
            return Err(ProviderError::InvalidResponse(
                "Provider response exceeded maximum allowed size.".into(),
            ));
        }

        let status = resp.status().as_u16();
        let mut headers = BTreeMap::new();
        for (k, v) in resp.headers() {
            if let Ok(val) = v.to_str() {
                headers.insert(k.as_str().to_ascii_lowercase(), val.to_string());
            }
        }
        let mut body = Vec::new();
        while let Some(chunk) = resp
            .chunk()
            .await
            .map_err(|_| ProviderError::Network("Failed reading response body.".into()))?
        {
            if body.len().saturating_add(chunk.len()) > Self::MAX_RESPONSE_BYTES {
                return Err(ProviderError::InvalidResponse(
                    "Provider response exceeded maximum allowed size.".into(),
                ));
            }
            body.extend_from_slice(&chunk);
        }

        Ok(HttpResponse {
            status,
            headers,
            body,
        })
    }
}

/// Injectable OS credential store.
#[async_trait]
pub trait SecretStore: Send + Sync {
    async fn get_secret(
        &self,
        service: &str,
        account: Option<&str>,
    ) -> Result<Option<SecretString>, ProviderError>;

    async fn has_secret(&self, service: &str, account: Option<&str>) -> bool {
        self.get_secret(service, account)
            .await
            .ok()
            .flatten()
            .is_some()
    }

    /// Non-blocking existence alias matching Swift `LiveKeychainAccess.hasGenericPassword`.
    async fn exists(&self, service: &str, account: Option<&str>) -> bool {
        self.has_secret(service, account).await
    }

    async fn set_secret(
        &self,
        service: &str,
        account: Option<&str>,
        secret: &SecretString,
    ) -> Result<(), ProviderError>;

    async fn delete_secret(
        &self,
        service: &str,
        account: Option<&str>,
    ) -> Result<(), ProviderError>;
}

/// Cross-platform native credential store backed by `keyring`:
/// - Windows Credential Manager on Windows
/// - D-Bus Secret Service / KWallet on Linux & FreeBSD
/// - macOS Keychain on macOS
pub struct KeyringSecretStore;

impl KeyringSecretStore {
    fn entry(service: &str, account: Option<&str>) -> Result<keyring::Entry, ProviderError> {
        let user = account.filter(|s| !s.is_empty()).unwrap_or("cupo");
        keyring::Entry::new(service, user)
            .map_err(|e| ProviderError::Unavailable(format!("Credential store unavailable: {e}")))
    }

    #[cfg(not(target_os = "macos"))]
    fn candidate_accounts(account: Option<String>) -> Vec<String> {
        match account {
            Some(a) if !a.is_empty() => vec![a],
            _ => {
                let mut list = vec!["cupo".to_string()];
                if let Ok(user) = std::env::var("USER").or_else(|_| std::env::var("USERNAME")) {
                    if !user.is_empty() && !list.contains(&user) {
                        list.push(user);
                    }
                }
                list
            }
        }
    }

    #[cfg(any(target_os = "linux", target_os = "freebsd"))]
    fn unix_dbus_session_present() -> bool {
        if let Ok(addr) = std::env::var("DBUS_SESSION_BUS_ADDRESS") {
            if !addr.trim().is_empty() {
                return true;
            }
        }
        if let Ok(runtime_dir) = std::env::var("XDG_RUNTIME_DIR") {
            let trimmed = runtime_dir.trim();
            if !trimmed.is_empty() && Path::new(trimmed).join("bus").exists() {
                return true;
            }
        }
        false
    }

    #[cfg(any(target_os = "linux", target_os = "freebsd"))]
    fn secret_service_in_backoff() -> bool {
        use std::sync::atomic::Ordering;
        let until = SECRET_SERVICE_BACKOFF_UNTIL.load(Ordering::Relaxed);
        until > Utc::now().timestamp()
    }

    #[cfg(any(target_os = "linux", target_os = "freebsd"))]
    fn mark_secret_service_unavailable() {
        use std::sync::atomic::Ordering;
        // Avoid blocking every provider during a scan when no Secret Service daemon is running.
        SECRET_SERVICE_BACKOFF_UNTIL.store(Utc::now().timestamp() + 15, Ordering::Relaxed);
    }
}

#[cfg(any(target_os = "linux", target_os = "freebsd"))]
static SECRET_SERVICE_BACKOFF_UNTIL: std::sync::atomic::AtomicI64 =
    std::sync::atomic::AtomicI64::new(0);

#[async_trait]
impl SecretStore for KeyringSecretStore {
    async fn get_secret(
        &self,
        service: &str,
        account: Option<&str>,
    ) -> Result<Option<SecretString>, ProviderError> {
        #[cfg(target_os = "macos")]
        {
            let mut cmd = Command::new("/usr/bin/security");
            cmd.arg("find-generic-password").arg("-s").arg(service);
            if let Some(acc) = account.filter(|s| !s.is_empty()) {
                cmd.arg("-a").arg(acc);
            }
            cmd.arg("-w")
                .stdin(Stdio::null())
                .stdout(Stdio::piped())
                .stderr(Stdio::null())
                .kill_on_drop(true);
            let output = tokio::time::timeout(Duration::from_secs(5), cmd.output())
                .await
                .map_err(|_| {
                    ProviderError::NeedsAuthentication(
                        "The keychain item could not be read. Unlock your keychain and try again."
                            .into(),
                    )
                })?
                .map_err(|_| {
                    ProviderError::Unavailable("macOS security CLI unavailable.".into())
                })?;
            match output.status.code() {
                Some(0) => {
                    let mut raw = String::from_utf8_lossy(&output.stdout).to_string();
                    if raw.ends_with('\n') {
                        raw.pop();
                    }
                    Ok(Some(SecretString::new(raw)))
                }
                Some(44) => Ok(None),
                _ => Ok(None),
            }
        }
        #[cfg(any(target_os = "linux", target_os = "freebsd"))]
        {
            if !Self::unix_dbus_session_present() || Self::secret_service_in_backoff() {
                return Ok(None);
            }
            let service = service.to_string();
            let account = account.map(str::to_string);
            let task = tokio::task::spawn_blocking(move || {
                for user in Self::candidate_accounts(account) {
                    let entry = Self::entry(&service, Some(&user))?;
                    match entry.get_password() {
                        Ok(pw) => return Ok(Some(SecretString::new(pw))),
                        Err(keyring::Error::NoEntry) => continue,
                        Err(
                            keyring::Error::PlatformFailure(_) | keyring::Error::NoStorageAccess(_),
                        ) => {
                            Self::mark_secret_service_unavailable();
                            return Ok(None);
                        }
                        Err(_) => return Ok(None),
                    }
                }
                Ok(None)
            });
            match tokio::time::timeout(Duration::from_secs(3), task).await {
                Ok(Ok(res)) => res,
                Ok(Err(_)) => Ok(None),
                Err(_) => {
                    Self::mark_secret_service_unavailable();
                    Ok(None)
                }
            }
        }
        #[cfg(target_os = "windows")]
        {
            let service = service.to_string();
            let account = account.map(str::to_string);
            let task = tokio::task::spawn_blocking(move || {
                for user in Self::candidate_accounts(account) {
                    let entry = Self::entry(&service, Some(&user))?;
                    match entry.get_password() {
                        Ok(pw) => return Ok(Some(SecretString::new(pw))),
                        Err(keyring::Error::NoEntry) => continue,
                        Err(_) => return Ok(None),
                    }
                }
                Ok(None)
            });
            match tokio::time::timeout(Duration::from_secs(3), task).await {
                Ok(Ok(res)) => res,
                _ => Ok(None),
            }
        }
    }

    async fn has_secret(&self, service: &str, account: Option<&str>) -> bool {
        #[cfg(target_os = "macos")]
        {
            // Attributes-only lookup without `-w`: never moves secret bytes into memory
            // and never triggers a blocking macOS Keychain access dialog.
            let mut cmd = Command::new("/usr/bin/security");
            cmd.arg("find-generic-password").arg("-s").arg(service);
            if let Some(acc) = account.filter(|s| !s.is_empty()) {
                cmd.arg("-a").arg(acc);
            }
            cmd.stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .kill_on_drop(true);
            matches!(
                tokio::time::timeout(Duration::from_secs(2), cmd.status()).await,
                Ok(Ok(status)) if status.success()
            )
        }
        #[cfg(any(target_os = "linux", target_os = "freebsd"))]
        {
            // Fast-fail cleanly when no D-Bus session bus or Secret Service daemon is running
            // (e.g. headless CI, FreeBSD jails, or fresh Hyprland/Daemonarchy without gnome-keyring).
            if !Self::unix_dbus_session_present() || Self::secret_service_in_backoff() {
                return false;
            }
            let service = service.to_string();
            let account = account.map(str::to_string);
            let task = tokio::task::spawn_blocking(move || {
                for user in Self::candidate_accounts(account) {
                    let Ok(entry) = Self::entry(&service, Some(&user)) else {
                        Self::mark_secret_service_unavailable();
                        return false;
                    };
                    match entry.get_password() {
                        Ok(mut pw) => {
                            pw.zeroize();
                            return true;
                        }
                        Err(keyring::Error::NoEntry) => continue,
                        Err(
                            keyring::Error::PlatformFailure(_) | keyring::Error::NoStorageAccess(_),
                        ) => {
                            Self::mark_secret_service_unavailable();
                            return false;
                        }
                        Err(_) => return false,
                    }
                }
                false
            });
            match tokio::time::timeout(Duration::from_millis(800), task).await {
                Ok(Ok(found)) => found,
                Ok(Err(_)) => false,
                Err(_) => {
                    Self::mark_secret_service_unavailable();
                    false
                }
            }
        }
        #[cfg(target_os = "windows")]
        {
            // Native Windows Credential Manager lookup (never prompts GUI for generic credentials).
            let service = service.to_string();
            let account = account.map(str::to_string);
            let task = tokio::task::spawn_blocking(move || {
                for user in Self::candidate_accounts(account) {
                    let Ok(entry) = Self::entry(&service, Some(&user)) else {
                        return false;
                    };
                    match entry.get_password() {
                        Ok(mut pw) => {
                            pw.zeroize();
                            return true;
                        }
                        Err(keyring::Error::NoEntry) => continue,
                        Err(_) => return false,
                    }
                }
                false
            });
            matches!(
                tokio::time::timeout(Duration::from_secs(2), task).await,
                Ok(Ok(true))
            )
        }
    }

    async fn set_secret(
        &self,
        service: &str,
        account: Option<&str>,
        secret: &SecretString,
    ) -> Result<(), ProviderError> {
        let service = service.to_string();
        let account = account.map(str::to_string);
        let value = secret.clone();
        tokio::task::spawn_blocking(move || {
            let entry = Self::entry(&service, account.as_deref())?;
            entry
                .set_password(value.expose())
                .map_err(|e| ProviderError::Unavailable(format!("Failed saving secret: {e}")))
        })
        .await
        .map_err(|_| ProviderError::Unavailable("Credential store save failed.".into()))?
    }

    async fn delete_secret(
        &self,
        service: &str,
        account: Option<&str>,
    ) -> Result<(), ProviderError> {
        let service = service.to_string();
        let account = account.map(str::to_string);
        tokio::task::spawn_blocking(move || {
            let entry = Self::entry(&service, account.as_deref())?;
            match entry.delete_credential() {
                Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
                Err(e) => Err(ProviderError::Unavailable(format!(
                    "Failed deleting secret: {e}"
                ))),
            }
        })
        .await
        .map_err(|_| ProviderError::Unavailable("Credential store delete failed.".into()))?
    }
}

/// Injectable read-only filesystem abstraction.
pub trait FileAccess: Send + Sync {
    fn exists(&self, path: &Path) -> bool;
    fn read_bytes(&self, path: &Path) -> Result<Vec<u8>, std::io::Error>;
    fn file_size(&self, path: &Path) -> Option<u64>;
    fn read_range(
        &self,
        path: &Path,
        offset: u64,
        max_len: usize,
    ) -> Result<Vec<u8>, std::io::Error>;
    fn list_dir(&self, path: &Path) -> Result<Vec<PathBuf>, std::io::Error>;
    fn modified_time(&self, path: &Path) -> Option<DateTime<Utc>> {
        fs::metadata(path)
            .ok()
            .and_then(|m| m.modified().ok())
            .map(DateTime::<Utc>::from)
    }
    fn canonicalize(&self, path: &Path) -> Option<PathBuf> {
        fs::canonicalize(path).ok()
    }
}

/// Real OS filesystem access (read-only).
pub struct OsFileAccess;

impl FileAccess for OsFileAccess {
    fn exists(&self, path: &Path) -> bool {
        path.exists()
    }

    fn read_bytes(&self, path: &Path) -> Result<Vec<u8>, std::io::Error> {
        fs::read(path)
    }

    fn file_size(&self, path: &Path) -> Option<u64> {
        fs::metadata(path).ok().map(|m| m.len())
    }

    fn read_range(
        &self,
        path: &Path,
        offset: u64,
        max_len: usize,
    ) -> Result<Vec<u8>, std::io::Error> {
        let mut f = File::open(path)?;
        f.seek(SeekFrom::Start(offset))?;
        let mut buf = vec![0u8; max_len];
        let mut filled = 0usize;
        while filled < max_len {
            match f.read(&mut buf[filled..]) {
                Ok(0) => break,
                Ok(n) => filled += n,
                Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                Err(e) => return Err(e),
            }
        }
        buf.truncate(filled);
        Ok(buf)
    }

    fn list_dir(&self, path: &Path) -> Result<Vec<PathBuf>, std::io::Error> {
        let mut out = Vec::new();
        for entry in fs::read_dir(path)? {
            out.push(entry?.path());
        }
        out.sort();
        Ok(out)
    }
}

/// Captured output of a child process invocation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProcessOutput {
    pub exit_code: i32,
    pub stdout: Vec<u8>,
    pub stderr: Vec<u8>,
}

impl ProcessOutput {
    pub fn stdout_str(&self) -> String {
        String::from_utf8_lossy(&self.stdout).to_string()
    }

    pub fn stderr_str(&self) -> String {
        String::from_utf8_lossy(&self.stderr).to_string()
    }
}

/// Injectable subprocess runner (never invokes a shell).
#[async_trait]
pub trait ProcessRunner: Send + Sync {
    fn locate(&self, tool_name: &str) -> Option<PathBuf>;

    async fn run(
        &self,
        executable: &Path,
        args: &[&str],
        env_overrides: &[(&str, &str)],
        timeout: Duration,
    ) -> Result<ProcessOutput, ProviderError>;

    async fn converse(
        &self,
        executable: &Path,
        args: &[&str],
        env_overrides: &[(&str, &str)],
        stdin_lines: &[String],
        timeout: Duration,
        is_complete: Box<dyn for<'a> Fn(&'a str) -> bool + Send + Sync>,
    ) -> Result<Vec<String>, ProviderError>;
}

/// Cross-platform OS subprocess runner.
pub struct OsProcessRunner;

impl OsProcessRunner {
    /// Maximum stdout/stderr bytes captured per child process (8 MiB, matching macOS `ChildProcess`).
    const MAX_OUTPUT_BYTES: usize = 8 << 20;
    /// Maximum lines collected during an interactive `converse` exchange.
    const MAX_CONVERSE_LINES: usize = 65_536;
    /// Dynamic-loader and interpreter hook variables stripped before spawning child CLIs.
    const STRIPPED_ENV_VARS: &'static [&'static str] = &[
        "LD_PRELOAD",
        "LD_LIBRARY_PATH",
        "LD_AUDIT",
        "DYLD_INSERT_LIBRARIES",
        "DYLD_LIBRARY_PATH",
        "DYLD_FRAMEWORK_PATH",
        "DYLD_FALLBACK_LIBRARY_PATH",
        "BASH_ENV",
        "ENV",
        "NODE_OPTIONS",
        "PYTHONSTARTUP",
        "PYTHONPATH",
        "RUBYOPT",
        "PERL5OPT",
        "GCONV_PATH",
        "HOSTALIASES",
        "LOCALDOMAIN",
        "RES_OPTIONS",
    ];

    fn sanitize_env(cmd: &mut Command) {
        for key in Self::STRIPPED_ENV_VARS {
            cmd.env_remove(key);
        }
    }

    async fn read_bounded<R: AsyncRead + Unpin>(
        mut reader: R,
        limit: usize,
    ) -> std::io::Result<Vec<u8>> {
        let mut out = Vec::new();
        let mut buf = [0u8; 8192];
        loop {
            let n = reader.read(&mut buf).await?;
            if n == 0 {
                break;
            }
            if out.len() < limit {
                let take = n.min(limit - out.len());
                out.extend_from_slice(&buf[..take]);
            }
        }
        Ok(out)
    }

    fn search_dirs() -> Vec<PathBuf> {
        let mut dirs_list = Vec::new();
        if let Ok(path_var) = std::env::var("PATH") {
            dirs_list.extend(std::env::split_paths(&path_var));
        }
        if let Some(home) = dirs::home_dir() {
            dirs_list.push(home.join(".local").join("bin"));
            dirs_list.push(home.join(".cargo").join("bin"));
            dirs_list.push(home.join(".npm-global").join("bin"));
            dirs_list.push(home.join(".nvm").join("current").join("bin"));
            dirs_list.push(home.join(".volta").join("bin"));
            dirs_list.push(home.join(".bun").join("bin"));
            dirs_list.push(home.join(".local").join("share").join("pnpm"));
            #[cfg(target_os = "windows")]
            {
                if let Some(appdata) = dirs::config_dir() {
                    dirs_list.push(appdata.join("npm"));
                }
                if let Some(local) = dirs::data_local_dir() {
                    dirs_list.push(local.join("Programs"));
                    dirs_list.push(local.join("pnpm"));
                }
                dirs_list.push(home.join("scoop").join("shims"));
            }
        }
        #[cfg(not(target_os = "windows"))]
        {
            dirs_list.push(PathBuf::from("/opt/homebrew/bin"));
            dirs_list.push(PathBuf::from("/usr/local/bin"));
            dirs_list.push(PathBuf::from("/usr/bin"));
        }
        dirs_list
    }
}

#[async_trait]
impl ProcessRunner for OsProcessRunner {
    fn locate(&self, tool_name: &str) -> Option<PathBuf> {
        let candidates: Vec<String> = {
            #[cfg(target_os = "windows")]
            {
                vec![
                    format!("{tool_name}.exe"),
                    format!("{tool_name}.cmd"),
                    format!("{tool_name}.bat"),
                    tool_name.to_string(),
                ]
            }
            #[cfg(not(target_os = "windows"))]
            {
                vec![tool_name.to_string()]
            }
        };
        for dir in Self::search_dirs() {
            for name in &candidates {
                let path = dir.join(name);
                if path.is_file() {
                    return Some(path);
                }
            }
        }
        None
    }

    async fn run(
        &self,
        executable: &Path,
        args: &[&str],
        env_overrides: &[(&str, &str)],
        timeout: Duration,
    ) -> Result<ProcessOutput, ProviderError> {
        let mut cmd = Command::new(executable);
        Self::sanitize_env(&mut cmd);
        cmd.args(args)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .kill_on_drop(true);
        for &(k, v) in env_overrides {
            cmd.env(k, v);
        }

        let mut child = cmd.spawn().map_err(|e| {
            if e.kind() == std::io::ErrorKind::NotFound {
                ProviderError::NotInstalled(format!(
                    "Executable {} was not found.",
                    executable.display()
                ))
            } else {
                ProviderError::Network(SecretRedactor::redact(&format!(
                    "Could not start process: {e}"
                )))
            }
        })?;

        let stdout_pipe = child.stdout.take();
        let stderr_pipe = child.stderr.take();
        let fut = async {
            let out_fut = async {
                match stdout_pipe {
                    Some(p) => Self::read_bounded(p, Self::MAX_OUTPUT_BYTES).await,
                    None => Ok(Vec::new()),
                }
            };
            let err_fut = async {
                match stderr_pipe {
                    Some(p) => Self::read_bounded(p, Self::MAX_OUTPUT_BYTES).await,
                    None => Ok(Vec::new()),
                }
            };
            let (stdout, stderr, status) = tokio::join!(out_fut, err_fut, child.wait());
            let status = status?;
            Ok::<ProcessOutput, std::io::Error>(ProcessOutput {
                exit_code: status.code().unwrap_or(-1),
                stdout: stdout?,
                stderr: stderr?,
            })
        };

        tokio::time::timeout(timeout, fut)
            .await
            .map_err(|_| ProviderError::Network("The CLI timed out before answering.".into()))?
            .map_err(|_| ProviderError::Network("Failed reading CLI output.".into()))
    }

    async fn converse(
        &self,
        executable: &Path,
        args: &[&str],
        env_overrides: &[(&str, &str)],
        stdin_lines: &[String],
        timeout: Duration,
        is_complete: Box<dyn for<'a> Fn(&'a str) -> bool + Send + Sync>,
    ) -> Result<Vec<String>, ProviderError> {
        let mut cmd = Command::new(executable);
        Self::sanitize_env(&mut cmd);
        cmd.args(args)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true);
        for &(k, v) in env_overrides {
            cmd.env(k, v);
        }

        let mut child = cmd.spawn().map_err(|e| {
            if e.kind() == std::io::ErrorKind::NotFound {
                ProviderError::NotInstalled(format!(
                    "Executable {} was not found.",
                    executable.display()
                ))
            } else {
                ProviderError::Network(SecretRedactor::redact(&format!(
                    "Could not start process: {e}"
                )))
            }
        })?;

        let mut stdin = child
            .stdin
            .take()
            .ok_or_else(|| ProviderError::Network("Could not open process stdin.".into()))?;
        let stdout = child
            .stdout
            .take()
            .ok_or_else(|| ProviderError::Network("Could not open process stdout.".into()))?;

        let write_payload: String = stdin_lines.iter().map(|l| format!("{l}\n")).collect();
        let fut = async {
            let _ = stdin.write_all(write_payload.as_bytes()).await;
            let _ = stdin.flush().await;

            let mut reader = BufReader::new(stdout).lines();
            let mut collected = Vec::new();
            let mut total_bytes = 0usize;
            while let Ok(Some(line)) = reader.next_line().await {
                let done = is_complete(&line);
                total_bytes = total_bytes.saturating_add(line.len());
                if total_bytes > Self::MAX_OUTPUT_BYTES
                    || collected.len() >= Self::MAX_CONVERSE_LINES
                {
                    break;
                }
                collected.push(line);
                if done {
                    break;
                }
            }
            let _ = child.kill().await;
            collected
        };

        tokio::time::timeout(timeout, fut)
            .await
            .map_err(|_| ProviderError::Network("The CLI timed out before answering.".into()))
    }
}

/// Injectable clock.
pub trait Clock: Send + Sync {
    fn now(&self) -> DateTime<Utc>;
}

pub struct SystemClock;

impl Clock for SystemClock {
    fn now(&self) -> DateTime<Utc> {
        Utc::now()
    }
}

/// Complete injectable runtime environment passed to every `UsageProvider`.
#[derive(Clone)]
pub struct ProviderEnv {
    pub http: Arc<dyn HttpClient>,
    pub secrets: Arc<dyn SecretStore>,
    pub files: Arc<dyn FileAccess>,
    pub processes: Arc<dyn ProcessRunner>,
    pub clock: Arc<dyn Clock>,
    pub home_dir: PathBuf,
    pub user_agent: String,
    pub env_vars: BTreeMap<String, String>,
}

impl ProviderEnv {
    pub fn live() -> Result<Self, ProviderError> {
        Ok(Self {
            http: Arc::new(ReqwestHttpClient::new()?),
            secrets: Arc::new(KeyringSecretStore),
            files: Arc::new(OsFileAccess),
            processes: Arc::new(OsProcessRunner),
            clock: Arc::new(SystemClock),
            home_dir: dirs::home_dir().unwrap_or_else(|| PathBuf::from(".")),
            user_agent: format!("Cupo/{}", env!("CARGO_PKG_VERSION")),
            env_vars: std::env::vars().collect(),
        })
    }

    pub fn now(&self) -> DateTime<Utc> {
        self.clock.now()
    }

    pub fn home(&self, segments: &[&str]) -> PathBuf {
        let mut p = self.home_dir.clone();
        for seg in segments {
            p.push(seg);
        }
        p
    }

    pub fn expand_tilde(&self, raw: &str) -> PathBuf {
        let trimmed = raw.trim();
        if trimmed == "~" {
            return self.home_dir.clone();
        }
        if let Some(rest) = trimmed
            .strip_prefix("~/")
            .or_else(|| trimmed.strip_prefix("~\\"))
        {
            return self.home_dir.join(rest);
        }
        PathBuf::from(trimmed)
    }

    pub fn env_var(&self, name: &str) -> Option<&str> {
        self.env_vars
            .get(name)
            .map(String::as_str)
            .filter(|s| !s.trim().is_empty())
    }
}

/// Offline test fakes so 100% of providers and declarative conformance suites run without I/O.
pub mod fakes {
    use super::*;
    use std::sync::Mutex;

    pub type HttpHandler =
        Arc<dyn Fn(&HttpRequest) -> Result<HttpResponse, ProviderError> + Send + Sync>;

    #[derive(Default)]
    pub struct FakeHttpClient {
        pub requests: Mutex<Vec<HttpRequest>>,
        routes: Mutex<Vec<(String, String, HttpHandler)>>,
        queue: Mutex<Vec<Result<HttpResponse, ProviderError>>>,
    }

    impl FakeHttpClient {
        pub fn new() -> Self {
            Self::default()
        }

        pub fn on<F>(&self, method: &str, url_contains: &str, handler: F)
        where
            F: Fn(&HttpRequest) -> Result<HttpResponse, ProviderError> + Send + Sync + 'static,
        {
            self.routes.lock().expect("routes").push((
                method.to_string(),
                url_contains.to_string(),
                Arc::new(handler),
            ));
        }

        pub fn enqueue(&self, response: Result<HttpResponse, ProviderError>) {
            self.queue.lock().expect("queue").push(response);
        }

        pub fn recorded_requests(&self) -> Vec<HttpRequest> {
            self.requests.lock().expect("requests").clone()
        }
    }

    #[async_trait]
    impl HttpClient for FakeHttpClient {
        async fn send(&self, request: HttpRequest) -> Result<HttpResponse, ProviderError> {
            self.requests
                .lock()
                .expect("requests")
                .push(request.clone());
            let mut q = self.queue.lock().expect("queue");
            if !q.is_empty() {
                return q.remove(0);
            }
            drop(q);
            let routes = self.routes.lock().expect("routes");
            for (method, frag, handler) in routes.iter() {
                if request.method.eq_ignore_ascii_case(method) && request.url.contains(frag) {
                    return handler(&request);
                }
            }
            Err(ProviderError::Network(format!(
                "No fake route matched {} {}",
                request.method, request.url
            )))
        }
    }

    #[derive(Default)]
    pub struct FakeSecretStore {
        items: Mutex<BTreeMap<(String, Option<String>), SecretString>>,
    }

    impl FakeSecretStore {
        pub fn new() -> Self {
            Self::default()
        }

        pub fn insert(&self, service: &str, account: Option<&str>, secret: &str) {
            self.items.lock().expect("secrets").insert(
                (service.to_string(), account.map(str::to_string)),
                SecretString::new(secret),
            );
        }
    }

    #[async_trait]
    impl SecretStore for FakeSecretStore {
        async fn get_secret(
            &self,
            service: &str,
            account: Option<&str>,
        ) -> Result<Option<SecretString>, ProviderError> {
            let map = self.items.lock().expect("secrets");
            if let Some(v) = map.get(&(service.to_string(), account.map(str::to_string))) {
                return Ok(Some(v.clone()));
            }
            if account.is_none() {
                return Ok(map
                    .iter()
                    .find(|((s, _), _)| s == service)
                    .map(|(_, v)| v.clone()));
            }
            Ok(None)
        }

        async fn set_secret(
            &self,
            service: &str,
            account: Option<&str>,
            secret: &SecretString,
        ) -> Result<(), ProviderError> {
            self.items.lock().expect("secrets").insert(
                (service.to_string(), account.map(str::to_string)),
                secret.clone(),
            );
            Ok(())
        }

        async fn delete_secret(
            &self,
            service: &str,
            account: Option<&str>,
        ) -> Result<(), ProviderError> {
            self.items
                .lock()
                .expect("secrets")
                .remove(&(service.to_string(), account.map(str::to_string)));
            Ok(())
        }
    }

    #[derive(Default)]
    pub struct InMemoryFileAccess {
        files: Mutex<BTreeMap<PathBuf, Vec<u8>>>,
        mtimes: Mutex<BTreeMap<PathBuf, DateTime<Utc>>>,
    }

    impl InMemoryFileAccess {
        pub fn new() -> Self {
            Self::default()
        }

        pub fn insert(&self, path: impl Into<PathBuf>, bytes: impl Into<Vec<u8>>) {
            self.files
                .lock()
                .expect("files")
                .insert(path.into(), bytes.into());
        }

        pub fn insert_with_mtime(
            &self,
            path: impl Into<PathBuf>,
            bytes: impl Into<Vec<u8>>,
            mtime: DateTime<Utc>,
        ) {
            let p = path.into();
            self.files
                .lock()
                .expect("files")
                .insert(p.clone(), bytes.into());
            self.mtimes.lock().expect("mtimes").insert(p, mtime);
        }
    }

    impl FileAccess for InMemoryFileAccess {
        fn exists(&self, path: &Path) -> bool {
            let map = self.files.lock().expect("files");
            map.contains_key(path) || map.keys().any(|k| k.starts_with(path))
        }

        fn read_bytes(&self, path: &Path) -> Result<Vec<u8>, std::io::Error> {
            self.files
                .lock()
                .expect("files")
                .get(path)
                .cloned()
                .ok_or_else(|| std::io::Error::new(std::io::ErrorKind::NotFound, "not found"))
        }

        fn file_size(&self, path: &Path) -> Option<u64> {
            self.files
                .lock()
                .expect("files")
                .get(path)
                .map(|b| b.len() as u64)
        }

        fn read_range(
            &self,
            path: &Path,
            offset: u64,
            max_len: usize,
        ) -> Result<Vec<u8>, std::io::Error> {
            let data = self.read_bytes(path)?;
            let start = (offset as usize).min(data.len());
            let end = start.saturating_add(max_len).min(data.len());
            Ok(data[start..end].to_vec())
        }

        fn list_dir(&self, path: &Path) -> Result<Vec<PathBuf>, std::io::Error> {
            let map = self.files.lock().expect("files");
            let mut out: Vec<PathBuf> = map
                .keys()
                .filter(|k| k.parent() == Some(path))
                .cloned()
                .collect();
            out.sort();
            Ok(out)
        }

        fn modified_time(&self, path: &Path) -> Option<DateTime<Utc>> {
            self.mtimes.lock().expect("mtimes").get(path).copied()
        }

        fn canonicalize(&self, path: &Path) -> Option<PathBuf> {
            if self.exists(path) {
                Some(path.to_path_buf())
            } else {
                None
            }
        }
    }

    #[derive(Default)]
    pub struct FakeProcessRunner {
        located: Mutex<BTreeMap<String, PathBuf>>,
        outputs: Mutex<Vec<Result<ProcessOutput, ProviderError>>>,
        converse_lines: Mutex<Vec<Result<Vec<String>, ProviderError>>>,
    }

    impl FakeProcessRunner {
        pub fn new() -> Self {
            Self::default()
        }

        pub fn register_tool(&self, name: &str, path: impl Into<PathBuf>) {
            self.located
                .lock()
                .expect("located")
                .insert(name.to_string(), path.into());
        }

        pub fn enqueue_output(&self, output: Result<ProcessOutput, ProviderError>) {
            self.outputs.lock().expect("outputs").push(output);
        }

        pub fn enqueue_converse(&self, lines: Result<Vec<String>, ProviderError>) {
            self.converse_lines.lock().expect("converse").push(lines);
        }
    }

    #[async_trait]
    impl ProcessRunner for FakeProcessRunner {
        fn locate(&self, tool_name: &str) -> Option<PathBuf> {
            self.located
                .lock()
                .expect("located")
                .get(tool_name)
                .cloned()
        }

        async fn run(
            &self,
            _executable: &Path,
            _args: &[&str],
            _env_overrides: &[(&str, &str)],
            _timeout: Duration,
        ) -> Result<ProcessOutput, ProviderError> {
            let mut q = self.outputs.lock().expect("outputs");
            if q.is_empty() {
                return Err(ProviderError::NotInstalled("No fake process output".into()));
            }
            q.remove(0)
        }

        async fn converse(
            &self,
            _executable: &Path,
            _args: &[&str],
            _env_overrides: &[(&str, &str)],
            _stdin_lines: &[String],
            _timeout: Duration,
            _is_complete: Box<dyn for<'a> Fn(&'a str) -> bool + Send + Sync>,
        ) -> Result<Vec<String>, ProviderError> {
            let mut q = self.converse_lines.lock().expect("converse");
            if q.is_empty() {
                return Err(ProviderError::NotInstalled("No fake converse lines".into()));
            }
            q.remove(0)
        }
    }

    pub struct FixedClock(pub DateTime<Utc>);

    impl Clock for FixedClock {
        fn now(&self) -> DateTime<Utc> {
            self.0
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Instant;

    #[tokio::test]
    async fn keyring_exists_is_non_blocking_for_missing_service() {
        let store = KeyringSecretStore;
        let start = Instant::now();
        let found = store
            .exists("cupo-nonexistent-test-service-00000000", None)
            .await;
        assert!(!found);
        assert!(
            start.elapsed() < Duration::from_secs(2),
            "KeyringSecretStore::exists must complete non-blockingly (<2s), took {:?}",
            start.elapsed()
        );
    }

    #[tokio::test]
    async fn fake_secret_store_exists_matches_has_secret() {
        let store = fakes::FakeSecretStore::new();
        assert!(!store.exists("svc", None).await);
        store.insert("svc", None, "top-secret-token");
        assert!(store.exists("svc", None).await);
        assert!(store.has_secret("svc", None).await);
        let secret = store.get_secret("svc", None).await.unwrap().unwrap();
        assert_eq!(format!("{secret:?}"), "SecretString([REDACTED])");
        assert_eq!(format!("{secret}"), "[REDACTED]");
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn os_process_runner_strips_dangerous_loader_env_vars() {
        let runner = OsProcessRunner;
        // Confirm sanitize_env removes loader/interpreter variables from child processes.
        let mut cmd = Command::new("/usr/bin/env");
        cmd.env("LD_PRELOAD", "/tmp/evil.so")
            .env("DYLD_INSERT_LIBRARIES", "/tmp/evil.dylib")
            .env("NODE_OPTIONS", "--require /tmp/evil.js");
        OsProcessRunner::sanitize_env(&mut cmd);
        let out = cmd.output().await.unwrap();
        let text = String::from_utf8_lossy(&out.stdout);
        assert!(!text.contains("LD_PRELOAD="));
        assert!(!text.contains("DYLD_INSERT_LIBRARIES="));
        assert!(!text.contains("NODE_OPTIONS="));

        // Verify OsProcessRunner::run works and bounds output cleanly.
        let res = runner
            .run(
                Path::new("/bin/echo"),
                &["cupo-ok"],
                &[],
                Duration::from_secs(5),
            )
            .await
            .unwrap();
        assert_eq!(res.exit_code, 0);
        assert_eq!(res.stdout_str().trim(), "cupo-ok");
    }

    #[test]
    fn os_file_access_read_range_reads_exact_span() {
        let dir = tempfile::TempDir::new().unwrap();
        let path = dir.path().join("sample.bin");
        let payload: Vec<u8> = (0u8..=255).cycle().take(8192).collect();
        fs::write(&path, &payload).unwrap();

        let files = OsFileAccess;
        let slice = files.read_range(&path, 128, 4096).unwrap();
        assert_eq!(slice.len(), 4096);
        assert_eq!(slice, payload[128..128 + 4096]);
    }
}
