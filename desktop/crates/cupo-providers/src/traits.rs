//! `UsageProvider` trait, `ProviderRegistry`, and cross-platform `TemplateDetector`.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::Arc;

use async_trait::async_trait;

use cupo_core::catalog::AgentTemplate;
use cupo_core::models::{
    AgentAccount, DetectionResult, ProviderError, ProviderKind, ProviderReading,
};

use crate::env::ProviderEnv;

/// Async provider interface implemented by every built-in and declarative provider.
#[async_trait]
pub trait UsageProvider: Send + Sync {
    fn kind(&self) -> ProviderKind;
    /// Cheap, offline check for whether this agent is installed/signed in.
    async fn detect(&self, env: &ProviderEnv) -> DetectionResult;
    /// Reads current usage windows and facts for `account`.
    async fn fetch_usage(
        &self,
        account: &AgentAccount,
        env: &ProviderEnv,
    ) -> Result<ProviderReading, ProviderError>;
}

/// Collection of registered providers keyed by `ProviderKind`.
#[derive(Clone, Default)]
pub struct ProviderRegistry {
    providers: BTreeMap<ProviderKind, Arc<dyn UsageProvider>>,
}

impl ProviderRegistry {
    pub fn new(providers: Vec<Arc<dyn UsageProvider>>) -> Self {
        let mut map = BTreeMap::new();
        for p in providers {
            map.insert(p.kind(), p);
        }
        Self { providers: map }
    }

    pub fn provider(&self, kind: ProviderKind) -> Option<Arc<dyn UsageProvider>> {
        self.providers.get(&kind).cloned()
    }

    pub fn kinds(&self) -> Vec<ProviderKind> {
        ProviderKind::ALL
            .iter()
            .copied()
            .filter(|k| self.providers.contains_key(k))
            .collect()
    }
}

/// Cross-platform hand-tracked agent template detector (Linux XDG/Flatpak/PATH,
/// Windows `%LOCALAPPDATA%`/`%APPDATA%`/PATH, macOS `/Applications`).
/// Performs existence checks ONLY: never reads file contents or launches commands.
pub struct TemplateDetector;

impl TemplateDetector {
    pub fn detect(template: &AgentTemplate, env: &ProviderEnv) -> DetectionResult {
        // 1. Platform desktop app install check
        if let Some(app_label) = Self::find_installed_app(template, env) {
            return DetectionResult::found(format!("{app_label} is installed."));
        }
        // 2. CLI command on search path
        for &cmd in template.commands {
            if env.processes.locate(cmd).is_some() {
                return DetectionResult::found(format!("The `{cmd}` command is installed."));
            }
        }
        // 3. Home settings / config folder
        for &rel in template.home_paths {
            if env.files.exists(&env.home_dir.join(rel)) {
                return DetectionResult::found("Its settings folder is present.");
            }
        }
        DetectionResult::not_found(format!(
            "{} was not found on this machine.",
            template.display_name
        ))
    }

    fn find_installed_app(template: &AgentTemplate, env: &ProviderEnv) -> Option<String> {
        // macOS `/Applications` & `~/Applications`
        for &bundle in template.app_names {
            let sys = PathBuf::from("/Applications").join(bundle);
            let usr = env.home(&["Applications", bundle]);
            if env.files.exists(&sys) || env.files.exists(&usr) {
                let title = bundle.strip_suffix(".app").unwrap_or(bundle);
                return Some(title.to_string());
            }
        }

        // Linux XDG desktop files & Flatpak exports
        let linux_app_dirs = [
            PathBuf::from("/usr/share/applications"),
            PathBuf::from("/usr/local/share/applications"),
            PathBuf::from("/var/lib/flatpak/exports/share/applications"),
            env.home(&[".local", "share", "applications"]),
            env.home(&[
                ".local",
                "share",
                "flatpak",
                "exports",
                "share",
                "applications",
            ]),
        ];
        for &desktop_id in template.linux_desktop_ids {
            let desktop_file = if desktop_id.ends_with(".desktop") {
                desktop_id.to_string()
            } else {
                format!("{desktop_id}.desktop")
            };
            for dir in &linux_app_dirs {
                if env.files.exists(&dir.join(&desktop_file)) {
                    return Some(template.display_name.to_string());
                }
            }
        }

        // Windows `%LOCALAPPDATA%` / `%APPDATA%`
        for env_key in ["LOCALAPPDATA", "APPDATA"] {
            if let Some(base) = env.env_var(env_key) {
                for &rel in template.windows_app_paths {
                    if env.files.exists(&PathBuf::from(base).join(rel)) {
                        return Some(template.display_name.to_string());
                    }
                }
            }
        }

        None
    }
}
