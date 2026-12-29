//! Safe bridge to the local `ai-rewire` CLI when installed.
//!
//! Invokes `ai-rewire` directly (no shell), with strict skill-name validation and minimal env.

use std::ffi::OsStr;
use std::fs;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use thiserror::Error;
use uuid::Uuid;

use crate::redactor::SecretRedactor;

#[derive(Debug, Error)]
pub enum AiRewireError {
    #[error("ai-rewire is not installed.")]
    NotInstalled,
    #[error("AI-Rewire is already running. Try again after it finishes.")]
    AlreadyRunning,
    #[error("Invalid skill name: {0}")]
    InvalidSkillName(String),
    #[error("Failed to execute ai-rewire: {0}")]
    ExecutionFailed(String),
    #[error("ai-rewire exited with status {code}: {stderr}")]
    CommandFailed { code: i32, stderr: String },
    #[error("Could not parse ai-rewire JSON output: {0}")]
    InvalidJson(String),
}

/// Structured summary extracted from `ai-rewire status --json`.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiRewireStatusSummary {
    pub session_count: u64,
    pub memory_file_count: u64,
    pub last_rebuilt_at: Option<String>,
    pub profile_cap_bytes: Option<usize>,
    pub operating_memory_cap_bytes: Option<usize>,
}

/// Output captured from a non-JSON `ai-rewire` invocation.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AiRewireOutput {
    pub stdout: String,
    pub stderr: String,
}

/// Validates an `ai-rewire` skill name: lowercase ASCII letters/digits separated by single hyphens.
pub fn is_valid_skill_name(name: &str) -> bool {
    !name.is_empty()
        && !name.starts_with('-')
        && !name.ends_with('-')
        && !name.contains("--")
        && name
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
}

/// Safe wrapper over the local `ai-rewire` CLI.
#[derive(Debug, Clone)]
pub struct AiRewireBridge {
    binary: PathBuf,
    home_dir: PathBuf,
    brain_dir: PathBuf,
}

/// Shared profile, operating memory, and skill drafts stored under `~/AI-Brain/shared`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiRewireSharedDraft {
    pub profile: String,
    pub operating_memory: String,
    pub profile_cap_bytes: usize,
    pub operating_memory_cap_bytes: usize,
    pub skills: Vec<AiRewireSkillEntry>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiRewireSkillEntry {
    pub name: String,
    pub locked: bool,
    pub size_bytes: Option<u64>,
}

impl AiRewireBridge {
    pub const DEFAULT_PROFILE_CAP_BYTES: usize = 1_375;
    pub const DEFAULT_OPERATING_MEMORY_CAP_BYTES: usize = 2_200;
    pub const DEFAULT_TIMEOUT: Duration = Duration::from_secs(120);
    pub const MAX_OUTPUT_BYTES: usize = 4 << 20;

    /// Locates `ai-rewire` in `~/.local/bin/ai-rewire` or on `PATH`.
    pub fn discover() -> Option<Self> {
        let home = dirs::home_dir()?;
        let binary = Self::find_binary(&home)?;
        let brain = home.join("AI-Brain");
        Some(Self {
            binary,
            home_dir: home,
            brain_dir: brain,
        })
    }

    pub fn with_paths(binary: PathBuf, home_dir: PathBuf, brain_dir: PathBuf) -> Self {
        Self {
            binary,
            home_dir,
            brain_dir,
        }
    }

    pub fn binary_path(&self) -> &Path {
        &self.binary
    }

    pub fn brain_dir(&self) -> &Path {
        &self.brain_dir
    }

    /// Reads shared profile, operating memory, caps, and skill metadata from `~/AI-Brain`.
    pub fn load_shared_draft(&self) -> AiRewireSharedDraft {
        let shared = self.brain_dir.join("shared");
        let skills_dir = shared.join("skills");
        let profile = fs::read_to_string(shared.join("profile.md")).unwrap_or_default();
        let operating_memory =
            fs::read_to_string(shared.join("operating-memory.md")).unwrap_or_default();

        let (profile_cap_bytes, operating_memory_cap_bytes) =
            fs::read_to_string(self.brain_dir.join("config.json"))
                .ok()
                .and_then(|raw| serde_json::from_str::<serde_json::Value>(&raw).ok())
                .map(|v| {
                    let p = v
                        .get("profile_cap_bytes")
                        .and_then(|x| x.as_u64())
                        .filter(|&x| x > 0)
                        .map(|x| x as usize)
                        .unwrap_or(Self::DEFAULT_PROFILE_CAP_BYTES);
                    let m = v
                        .get("operating_memory_cap_bytes")
                        .and_then(|x| x.as_u64())
                        .filter(|&x| x > 0)
                        .map(|x| x as usize)
                        .unwrap_or(Self::DEFAULT_OPERATING_MEMORY_CAP_BYTES);
                    (p, m)
                })
                .unwrap_or((
                    Self::DEFAULT_PROFILE_CAP_BYTES,
                    Self::DEFAULT_OPERATING_MEMORY_CAP_BYTES,
                ));

        let mut skills = Vec::new();
        if let Ok(entries) = fs::read_dir(&skills_dir) {
            for entry in entries.flatten() {
                let path = entry.path();
                if !path.is_dir() {
                    continue;
                }
                let Some(name) = entry.file_name().to_str().map(str::to_string) else {
                    continue;
                };
                let skill_md = path.join("SKILL.md");
                if !is_valid_skill_name(&name) || !skill_md.is_file() {
                    continue;
                }
                let locked = path.join("LOCKED").exists();
                let size_bytes = fs::metadata(&skill_md).ok().map(|m| m.len());
                skills.push(AiRewireSkillEntry {
                    name,
                    locked,
                    size_bytes,
                });
            }
        }
        skills.sort_by(|a, b| a.name.cmp(&b.name));

        AiRewireSharedDraft {
            profile,
            operating_memory,
            profile_cap_bytes,
            operating_memory_cap_bytes,
            skills,
        }
    }

    fn find_binary(home: &Path) -> Option<PathBuf> {
        let path_var = std::env::var_os("PATH");
        Self::find_binary_in(home, path_var.as_deref())
    }

    /// Cross-platform discovery checking `$HOME/.local/bin`, `%USERPROFILE%\.local\bin`,
    /// `%LOCALAPPDATA%\Programs\ai-rewire`, `~/.cargo/bin`, common Unix prefixes, and `PATH`.
    pub fn find_binary_in(home: &Path, path_var: Option<&OsStr>) -> Option<PathBuf> {
        #[cfg(target_os = "windows")]
        let bin_names: &[&str] = &["ai-rewire.exe", "ai-rewire.cmd", "ai-rewire"];
        #[cfg(not(target_os = "windows"))]
        let bin_names: &[&str] = &["ai-rewire"];

        let mut search_dirs: Vec<PathBuf> = vec![
            home.join(".local").join("bin"),
            home.join(".cargo").join("bin"),
        ];

        #[cfg(target_os = "windows")]
        {
            if let Some(up) = std::env::var_os("USERPROFILE") {
                let up_path = PathBuf::from(up);
                search_dirs.push(up_path.join(".local").join("bin"));
                search_dirs.push(up_path.join(".cargo").join("bin"));
            }
            if let Some(local) = std::env::var_os("LOCALAPPDATA") {
                search_dirs.push(PathBuf::from(local).join("Programs").join("ai-rewire"));
            }
        }
        #[cfg(not(target_os = "windows"))]
        {
            search_dirs.push(PathBuf::from("/usr/local/bin"));
            search_dirs.push(PathBuf::from("/opt/homebrew/bin"));
        }

        if let Some(pv) = path_var {
            search_dirs.extend(std::env::split_paths(pv));
        }

        for dir in search_dirs {
            for name in bin_names {
                let candidate = dir.join(name);
                if candidate.is_file() {
                    return Some(candidate);
                }
            }
        }
        None
    }

    /// Parses all supported `ai-rewire status --json` shapes (including `sessions_total` & `last_run`).
    pub fn parse_status_json(v: &serde_json::Value) -> AiRewireStatusSummary {
        let session_count = v
            .get("sessions_total")
            .or_else(|| v.get("sessions"))
            .or_else(|| v.get("session_count"))
            .or_else(|| v.get("sessionCount"))
            .and_then(|x| x.as_u64())
            .unwrap_or(0);
        let memory_file_count = v
            .get("memory_files")
            .or_else(|| v.get("memoryFiles"))
            .or_else(|| v.get("memory_file_count"))
            .and_then(|x| x.as_u64())
            .unwrap_or(0);
        let last_rebuilt_at = v
            .get("last_run")
            .or_else(|| v.get("last_rebuilt_at"))
            .or_else(|| v.get("lastRebuiltAt"))
            .or_else(|| v.get("rebuilt_at"))
            .and_then(|x| x.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string);
        let profile_cap_bytes = v
            .get("shared")
            .and_then(|s| s.get("profile_cap"))
            .or_else(|| v.get("profile_cap_bytes"))
            .and_then(|x| x.as_u64())
            .filter(|&x| x > 0)
            .map(|x| x as usize);
        let operating_memory_cap_bytes = v
            .get("shared")
            .and_then(|s| s.get("operating_memory_cap"))
            .or_else(|| v.get("operating_memory_cap_bytes"))
            .and_then(|x| x.as_u64())
            .filter(|&x| x > 0)
            .map(|x| x as usize);

        AiRewireStatusSummary {
            session_count,
            memory_file_count,
            last_rebuilt_at,
            profile_cap_bytes,
            operating_memory_cap_bytes,
        }
    }

    /// Builds the fixed argument list for any subcommand.
    pub fn build_args(&self, subcommand: &[&str]) -> Vec<String> {
        let mut args = vec![
            "--home".to_string(),
            self.home_dir.to_string_lossy().to_string(),
            "--brain".to_string(),
            self.brain_dir.to_string_lossy().to_string(),
        ];
        args.extend(subcommand.iter().map(|s| (*s).to_string()));
        args
    }

    fn read_stream_bounded<R: Read + Send + 'static>(
        reader: Option<R>,
        cap: usize,
    ) -> std::thread::JoinHandle<Vec<u8>> {
        std::thread::spawn(move || {
            let Some(mut r) = reader else {
                return Vec::new();
            };
            let mut out = Vec::new();
            let mut chunk = [0u8; 8192];
            loop {
                match r.read(&mut chunk) {
                    Ok(0) => break,
                    Ok(n) => {
                        if out.len() < cap {
                            let take = n.min(cap - out.len());
                            out.extend_from_slice(&chunk[..take]);
                        }
                    }
                    Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                    Err(_) => break,
                }
            }
            out
        })
    }

    fn run_raw(&self, subcommand: &[&str]) -> Result<AiRewireOutput, AiRewireError> {
        self.run_raw_with_timeout(subcommand, Self::DEFAULT_TIMEOUT)
    }

    fn run_raw_with_timeout(
        &self,
        subcommand: &[&str],
        timeout: Duration,
    ) -> Result<AiRewireOutput, AiRewireError> {
        if !self.binary.is_file() {
            return Err(AiRewireError::NotInstalled);
        }
        let args = self.build_args(subcommand);
        let mut cmd = Command::new(&self.binary);
        cmd.args(&args)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        cmd.env_clear();
        cmd.env("HOME", &self.home_dir);
        #[cfg(target_os = "windows")]
        {
            for key in [
                "USERPROFILE",
                "SYSTEMROOT",
                "LOCALAPPDATA",
                "APPDATA",
                "TEMP",
                "TMP",
                "PATH",
            ] {
                if let Ok(val) = std::env::var(key) {
                    cmd.env(key, val);
                }
            }
        }
        #[cfg(not(target_os = "windows"))]
        {
            cmd.env("PATH", "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin");
            cmd.env("LANG", "en_US.UTF-8");
        }

        let mut child = cmd
            .spawn()
            .map_err(|e| AiRewireError::ExecutionFailed(SecretRedactor::redact(&e.to_string())))?;

        let stdout_handle = Self::read_stream_bounded(child.stdout.take(), Self::MAX_OUTPUT_BYTES);
        let stderr_handle = Self::read_stream_bounded(child.stderr.take(), Self::MAX_OUTPUT_BYTES);

        let start = Instant::now();
        let status = loop {
            match child.try_wait() {
                Ok(Some(st)) => break st,
                Ok(None) => {
                    if start.elapsed() >= timeout {
                        let _ = child.kill();
                        let _ = child.wait();
                        // Do not join reader threads on timeout: a grandchild process may
                        // still hold the stdout/stderr write ends open (e.g. Linux /bin/sh
                        // spawning a child), which would defeat the timeout deadline.
                        drop(stdout_handle);
                        drop(stderr_handle);
                        return Err(AiRewireError::ExecutionFailed(format!(
                            "ai-rewire timed out after {}s.",
                            timeout.as_secs()
                        )));
                    }
                    std::thread::sleep(Duration::from_millis(25));
                }
                Err(e) => {
                    let _ = child.kill();
                    let _ = child.wait();
                    drop(stdout_handle);
                    drop(stderr_handle);
                    return Err(AiRewireError::ExecutionFailed(SecretRedactor::redact(
                        &e.to_string(),
                    )));
                }
            }
        };

        let stdout_bytes = stdout_handle.join().unwrap_or_default();
        let stderr_bytes = stderr_handle.join().unwrap_or_default();

        let stdout = SecretRedactor::redact(&String::from_utf8_lossy(&stdout_bytes));
        let stderr = SecretRedactor::redact(&String::from_utf8_lossy(&stderr_bytes));
        if !status.success() {
            let combined = format!("{stdout}\n{stderr}").to_ascii_lowercase();
            if combined.contains("another ai-rewire run is active") {
                return Err(AiRewireError::AlreadyRunning);
            }
            return Err(AiRewireError::CommandFailed {
                code: status.code().unwrap_or(-1),
                stderr,
            });
        }
        Ok(AiRewireOutput { stdout, stderr })
    }

    fn run_json(&self, subcommand: &[&str]) -> Result<serde_json::Value, AiRewireError> {
        let out = self.run_raw(subcommand)?;
        serde_json::from_str(&out.stdout).map_err(|e| AiRewireError::InvalidJson(e.to_string()))
    }

    pub fn status_json(&self) -> Result<serde_json::Value, AiRewireError> {
        self.run_json(&["status", "--json"])
    }

    pub fn run(&self) -> Result<AiRewireOutput, AiRewireError> {
        self.run_raw(&["run"])
    }

    pub fn memory_show_json(&self) -> Result<serde_json::Value, AiRewireError> {
        self.run_json(&["memory", "show", "--json"])
    }

    pub fn skill_list_json(&self) -> Result<serde_json::Value, AiRewireError> {
        self.run_json(&["skill", "list", "--json"])
    }

    pub fn skill_audit_json(&self) -> Result<serde_json::Value, AiRewireError> {
        self.run_json(&["skill", "audit", "--json"])
    }

    pub fn skill_lock(&self, name: &str) -> Result<AiRewireOutput, AiRewireError> {
        if !is_valid_skill_name(name) {
            return Err(AiRewireError::InvalidSkillName(name.to_string()));
        }
        self.run_raw(&["skill", "lock", name])
    }

    pub fn skill_unlock(&self, name: &str) -> Result<AiRewireOutput, AiRewireError> {
        if !is_valid_skill_name(name) {
            return Err(AiRewireError::InvalidSkillName(name.to_string()));
        }
        self.run_raw(&["skill", "unlock", name])
    }

    pub fn skill_remove(&self, name: &str) -> Result<AiRewireOutput, AiRewireError> {
        if !is_valid_skill_name(name) {
            return Err(AiRewireError::InvalidSkillName(name.to_string()));
        }
        self.run_raw(&["skill", "remove", name])
    }

    pub fn save_profile(&self, content: &str) -> Result<AiRewireOutput, AiRewireError> {
        self.run_with_private_file("profile", content)
    }

    pub fn save_operating_memory(&self, content: &str) -> Result<AiRewireOutput, AiRewireError> {
        self.run_with_private_file("operating-memory", content)
    }

    fn run_with_private_file(
        &self,
        subcommand: &str,
        content: &str,
    ) -> Result<AiRewireOutput, AiRewireError> {
        let tmp = std::env::temp_dir().join(format!("cupo-ai-rewire-{}.md", Uuid::new_v4()));
        let write_res = (|| -> std::io::Result<()> {
            #[cfg(unix)]
            let mut file = {
                use std::os::unix::fs::OpenOptionsExt;
                fs::OpenOptions::new()
                    .create_new(true)
                    .write(true)
                    .mode(0o600)
                    .open(&tmp)?
            };
            #[cfg(not(unix))]
            let mut file = fs::OpenOptions::new()
                .create_new(true)
                .write(true)
                .open(&tmp)?;
            file.write_all(content.as_bytes())?;
            file.sync_all()?;
            Ok(())
        })();
        if let Err(e) = write_res {
            let _ = fs::remove_file(&tmp);
            return Err(AiRewireError::ExecutionFailed(SecretRedactor::redact(
                &e.to_string(),
            )));
        }
        let tmp_str = tmp.to_string_lossy().to_string();
        let res = self.run_raw(&[subcommand, "--file", &tmp_str]);
        let _ = fs::remove_file(&tmp);
        res
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_skill_names_strictly() {
        assert!(is_valid_skill_name("rust-core"));
        assert!(is_valid_skill_name("a1"));
        assert!(!is_valid_skill_name(""));
        assert!(!is_valid_skill_name("-leading"));
        assert!(!is_valid_skill_name("trailing-"));
        assert!(!is_valid_skill_name("double--dash"));
        assert!(!is_valid_skill_name("UpperCase"));
        assert!(!is_valid_skill_name("../escape"));
        assert!(!is_valid_skill_name("a;rm -rf"));
    }

    #[test]
    fn builds_safe_argv_and_rejects_bad_skill_lock() {
        let bridge = AiRewireBridge::with_paths(
            PathBuf::from("/nonexistent/ai-rewire"),
            PathBuf::from("/tmp/home"),
            PathBuf::from("/tmp/home/AI-Brain"),
        );
        assert_eq!(
            bridge.build_args(&["status", "--json"]),
            vec![
                "--home",
                "/tmp/home",
                "--brain",
                "/tmp/home/AI-Brain",
                "status",
                "--json"
            ]
        );
        assert!(matches!(
            bridge.skill_lock("../evil"),
            Err(AiRewireError::InvalidSkillName(_))
        ));
        assert!(matches!(
            bridge.skill_unlock("valid-skill"),
            Err(AiRewireError::NotInstalled)
        ));
    }

    #[test]
    fn parses_live_status_json_with_sessions_total_and_last_run() {
        let doc = serde_json::json!({
            "exists": true,
            "format": 4,
            "last_run": "2026-12-22 15:26",
            "memory_files": 173,
            "sessions_total": 22040,
            "shared": {
                "profile_cap": 1375,
                "operating_memory_cap": 2200
            }
        });
        let summary = AiRewireBridge::parse_status_json(&doc);
        assert_eq!(summary.session_count, 22_040);
        assert_eq!(summary.memory_file_count, 173);
        assert_eq!(summary.last_rebuilt_at.as_deref(), Some("2026-12-22 15:26"));
        assert_eq!(summary.profile_cap_bytes, Some(1375));
        assert_eq!(summary.operating_memory_cap_bytes, Some(2200));
    }

    #[test]
    fn finds_binary_in_local_bin_or_path_and_returns_none_when_absent() {
        let tmp = tempfile::TempDir::new().unwrap();
        let home = tmp.path();
        assert_eq!(
            AiRewireBridge::find_binary_in(home, Some(OsStr::new(""))),
            None
        );

        let local_bin = home.join(".local").join("bin");
        fs::create_dir_all(&local_bin).unwrap();
        #[cfg(target_os = "windows")]
        let expected = local_bin.join("ai-rewire.exe");
        #[cfg(not(target_os = "windows"))]
        let expected = local_bin.join("ai-rewire");
        fs::write(&expected, b"stub").unwrap();

        assert_eq!(
            AiRewireBridge::find_binary_in(home, Some(OsStr::new(""))),
            Some(expected)
        );
    }

    #[cfg(unix)]
    #[test]
    fn run_raw_with_timeout_kills_hung_subprocess() {
        use std::os::unix::fs::PermissionsExt;
        let tmp = tempfile::TempDir::new().unwrap();
        let script = tmp.path().join("hang-rewire");
        fs::write(&script, b"#!/bin/sh\nsleep 5\n").unwrap();
        fs::set_permissions(&script, fs::Permissions::from_mode(0o700)).unwrap();

        let bridge = AiRewireBridge::with_paths(
            script,
            tmp.path().to_path_buf(),
            tmp.path().join("AI-Brain"),
        );
        let started = Instant::now();
        let res = bridge.run_raw_with_timeout(&["status"], Duration::from_millis(150));
        assert!(started.elapsed() < Duration::from_secs(2));
        assert!(
            matches!(res, Err(AiRewireError::ExecutionFailed(msg)) if msg.contains("timed out"))
        );
    }
}
