//! Omarchy & Daemonarchy dynamic Hyprland theme reader.
//!
//! Reads `~/.config/omarchy/current/theme/` (Linux/Omarchy) and
//! `~/.config/daemonarchy/current/theme/` (FreeBSD/Daemonarchy) (`colors.toml`, `waybar.css`,
//! `alacritty.toml`, `hyprland.conf`) into structured RGB/hex theme tokens with graceful fallback.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

/// An sRGB color stored as exact 8-bit channels.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct RgbColor {
    pub r: u8,
    pub g: u8,
    pub b: u8,
}

impl RgbColor {
    pub const fn new(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b }
    }

    /// Parses `#RRGGBB`, `0xRRGGBB`, `RRGGBB`, `rgb(r,g,b)`, or `rgba(RRGGBBAA)` / `rgb(RRGGBB)`.
    pub fn parse(raw: &str) -> Option<Self> {
        let s = raw.trim().trim_matches('"').trim_matches('\'').trim();

        // Hyprland `rgb(rrggbb)` or `rgba(rrggbbaa)`
        if let Some(inner) = s
            .strip_prefix("rgba(")
            .or_else(|| s.strip_prefix("rgb("))
            .and_then(|v| v.strip_suffix(')'))
        {
            let inner = inner.trim();
            if inner.contains(',') {
                let parts: Vec<&str> = inner.split(',').map(str::trim).collect();
                if parts.len() >= 3 {
                    let r = parts[0].parse::<u8>().ok()?;
                    let g = parts[1].parse::<u8>().ok()?;
                    let b = parts[2].parse::<u8>().ok()?;
                    return Some(Self::new(r, g, b));
                }
            }
            if inner.len() == 6 || inner.len() == 8 {
                return Self::parse_hex_6(&inner[..6]);
            }
        }

        let hex = s
            .strip_prefix('#')
            .or_else(|| s.strip_prefix("0x"))
            .or_else(|| s.strip_prefix("0X"))
            .unwrap_or(s);
        if hex.len() == 6 || hex.len() == 8 {
            return Self::parse_hex_6(&hex[..6]);
        }
        None
    }

    fn parse_hex_6(hex: &str) -> Option<Self> {
        if hex.len() != 6 || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
            return None;
        }
        let r = u8::from_str_radix(&hex[0..2], 16).ok()?;
        let g = u8::from_str_radix(&hex[2..4], 16).ok()?;
        let b = u8::from_str_radix(&hex[4..6], 16).ok()?;
        Some(Self::new(r, g, b))
    }

    pub fn to_hex(self) -> String {
        format!("#{:02x}{:02x}{:02x}", self.r, self.g, self.b)
    }

    /// Relative luminance heuristic (`0.0..=1.0`) to classify light vs dark backgrounds.
    pub fn luminance(self) -> f64 {
        (0.2126 * f64::from(self.r) + 0.7152 * f64::from(self.g) + 0.0722 * f64::from(self.b))
            / 255.0
    }

    /// Linear blend toward `other` (`t` in `0.0..=1.0`).
    pub fn blend(self, other: Self, t: f64) -> Self {
        let t = t.clamp(0.0, 1.0);
        let mix = |a: u8, b: u8| ((f64::from(a) * (1.0 - t) + f64::from(b) * t).round()) as u8;
        Self::new(
            mix(self.r, other.r),
            mix(self.g, other.g),
            mix(self.b, other.b),
        )
    }
}

/// Structured Cupo palette resolved from Omarchy's active theme (or default fallback).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OmarchyTheme {
    pub detected: bool,
    pub theme_name: Option<String>,
    pub source_file: Option<String>,
    pub is_dark: bool,
    pub background: RgbColor,
    pub surface: RgbColor,
    pub foreground: RgbColor,
    pub muted: RgbColor,
    pub accent: RgbColor,
    pub border: RgbColor,
    pub normal: RgbColor,
    pub elevated: RgbColor,
    pub warning: RgbColor,
    pub critical: RgbColor,
    pub background_hex: String,
    pub surface_hex: String,
    pub foreground_hex: String,
    pub muted_hex: String,
    pub accent_hex: String,
    pub border_hex: String,
    pub normal_hex: String,
    pub elevated_hex: String,
    pub warning_hex: String,
    pub critical_hex: String,
}

impl Default for OmarchyTheme {
    fn default() -> Self {
        Self::fallback_dark()
    }
}

impl OmarchyTheme {
    /// Clean Tokyo-Night-inspired default palette used when Omarchy is not present.
    pub fn fallback_dark() -> Self {
        Self::from_tokens(
            false,
            None,
            None,
            RgbColor::new(0x1a, 0x1b, 0x26),
            RgbColor::new(0xc0, 0xca, 0xf5),
            RgbColor::new(0x7a, 0xa2, 0xf7),
            RgbColor::new(0x9e, 0xce, 0x6a),
            RgbColor::new(0xe0, 0xaf, 0x68),
            RgbColor::new(0xff, 0x9e, 0x64),
            RgbColor::new(0xf7, 0x76, 0x8e),
            None,
        )
    }

    fn xdg_config_base() -> Option<PathBuf> {
        std::env::var("XDG_CONFIG_HOME")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .map(PathBuf::from)
            .or_else(|| dirs::home_dir().map(|h| h.join(".config")))
    }

    /// Candidate theme directories under `config_base`, ordered by OS preference
    /// (Daemonarchy first on FreeBSD, Omarchy first on Linux/other Unix).
    pub fn candidate_theme_dirs_in(config_base: &Path) -> Vec<PathBuf> {
        let daemonarchy = config_base
            .join("daemonarchy")
            .join("current")
            .join("theme");
        let omarchy = config_base.join("omarchy").join("current").join("theme");
        if cfg!(target_os = "freebsd") {
            vec![daemonarchy, omarchy]
        } else {
            vec![omarchy, daemonarchy]
        }
    }

    /// Candidate theme directories for the current user (`daemonarchy` and `omarchy`).
    pub fn candidate_theme_dirs() -> Vec<PathBuf> {
        Self::xdg_config_base()
            .map(|base| Self::candidate_theme_dirs_in(&base))
            .unwrap_or_default()
    }

    /// Returns the active theme directory (first existing candidate, or platform default).
    pub fn default_theme_dir() -> Option<PathBuf> {
        let dirs = Self::candidate_theme_dirs();
        dirs.iter()
            .find(|p| p.exists())
            .cloned()
            .or_else(|| dirs.into_iter().next())
    }

    /// Reads the live Omarchy / Daemonarchy theme, returning `None` if absent.
    pub fn load_current() -> Option<Self> {
        for dir in Self::candidate_theme_dirs() {
            if let Some(theme) = Self::load_from_dir(&dir) {
                return Some(theme);
            }
        }
        None
    }

    /// Reads the Omarchy theme or falls back gracefully when not on Omarchy.
    pub fn load_or_fallback() -> Self {
        Self::load_current().unwrap_or_else(Self::fallback_dark)
    }

    /// Parses an Omarchy theme directory (`colors.toml`, `waybar.css`, `alacritty.toml`, `hyprland.conf`).
    pub fn load_from_dir(dir: &Path) -> Option<Self> {
        if !dir.exists() {
            return None;
        }
        let theme_name = fs::canonicalize(dir)
            .ok()
            .and_then(|p| p.file_name().map(|n| n.to_string_lossy().to_string()))
            .or_else(|| {
                fs::read_to_string(dir.parent()?.join("theme.name"))
                    .ok()
                    .map(|s| s.trim().to_string())
                    .filter(|s| !s.is_empty())
            });

        let mut kv: HashMap<String, RgbColor> = HashMap::new();
        let mut sources: Vec<&str> = Vec::new();

        if let Ok(text) = fs::read_to_string(dir.join("colors.toml")) {
            parse_colors_toml(&text, &mut kv);
            sources.push("colors.toml");
        }
        if let Ok(text) = fs::read_to_string(dir.join("waybar.css")) {
            parse_waybar_css(&text, &mut kv);
            sources.push("waybar.css");
        }
        if let Ok(text) = fs::read_to_string(dir.join("alacritty.toml")) {
            parse_alacritty_toml(&text, &mut kv);
            sources.push("alacritty.toml");
        }
        if let Ok(text) = fs::read_to_string(dir.join("hyprland.conf")) {
            parse_hyprland_conf(&text, &mut kv);
            sources.push("hyprland.conf");
        }

        if kv.is_empty() {
            return None;
        }

        let pick = |keys: &[&str], default: RgbColor| -> RgbColor {
            keys.iter()
                .find_map(|k| kv.get(*k).copied())
                .unwrap_or(default)
        };

        let bg = pick(
            &["background", "bg", "base"],
            RgbColor::new(0x1a, 0x1b, 0x26),
        );
        let fg = pick(
            &["foreground", "fg", "text"],
            RgbColor::new(0xc0, 0xca, 0xf5),
        );
        let accent = pick(
            &[
                "accent",
                "color4",
                "blue",
                "active_border",
                "selection_background",
            ],
            RgbColor::new(0x7a, 0xa2, 0xf7),
        );
        let normal = pick(
            &["color2", "green", "success"],
            RgbColor::new(0x9e, 0xce, 0x6a),
        );
        let elevated = pick(
            &["color3", "yellow", "warning"],
            RgbColor::new(0xe0, 0xaf, 0x68),
        );
        let warning = pick(
            &["color11", "orange", "color3", "yellow"],
            elevated.blend(RgbColor::new(0xff, 0x77, 0x33), 0.45),
        );
        let critical = pick(
            &["color1", "red", "error", "critical"],
            RgbColor::new(0xf7, 0x76, 0x8e),
        );
        let border = kv
            .get("active_border")
            .or_else(|| kv.get("border"))
            .copied();

        Some(Self::from_tokens(
            true,
            theme_name,
            Some(sources.join(", ")),
            bg,
            fg,
            accent,
            normal,
            elevated,
            warning,
            critical,
            border,
        ))
    }

    #[allow(clippy::too_many_arguments)]
    fn from_tokens(
        detected: bool,
        theme_name: Option<String>,
        source_file: Option<String>,
        background: RgbColor,
        foreground: RgbColor,
        accent: RgbColor,
        normal: RgbColor,
        elevated: RgbColor,
        warning: RgbColor,
        critical: RgbColor,
        explicit_border: Option<RgbColor>,
    ) -> Self {
        let is_dark = background.luminance() < 0.5;
        let surface = if is_dark {
            background.blend(foreground, 0.07)
        } else {
            background.blend(RgbColor::new(0x00, 0x00, 0x00), 0.04)
        };
        let muted = background.blend(foreground, 0.58);
        let border = explicit_border.unwrap_or_else(|| background.blend(foreground, 0.18));

        Self {
            detected,
            theme_name,
            source_file,
            is_dark,
            background,
            surface,
            foreground,
            muted,
            accent,
            border,
            normal,
            elevated,
            warning,
            critical,
            background_hex: background.to_hex(),
            surface_hex: surface.to_hex(),
            foreground_hex: foreground.to_hex(),
            muted_hex: muted.to_hex(),
            accent_hex: accent.to_hex(),
            border_hex: border.to_hex(),
            normal_hex: normal.to_hex(),
            elevated_hex: elevated.to_hex(),
            warning_hex: warning.to_hex(),
            critical_hex: critical.to_hex(),
        }
    }
}

fn parse_colors_toml(text: &str, out: &mut HashMap<String, RgbColor>) {
    for line in text.lines() {
        let stripped = line.split('#').next().unwrap_or(line).trim();
        // Keep `#RRGGBB` inside quotes! Handle inline comments safely:
        let clean = strip_toml_comment(line).trim().to_string();
        let target = if clean.is_empty() { stripped } else { &clean };
        let Some((k, v)) = target.split_once('=') else {
            continue;
        };
        let key = k.trim().to_lowercase();
        if let Some(color) = RgbColor::parse(v) {
            out.entry(key).or_insert(color);
        }
    }
}

fn strip_toml_comment(line: &str) -> &str {
    let mut in_single = false;
    let mut in_double = false;
    for (idx, ch) in line.char_indices() {
        match ch {
            '\'' if !in_double => in_single = !in_single,
            '"' if !in_single => in_double = !in_double,
            '#' if !in_single && !in_double => return &line[..idx],
            _ => {}
        }
    }
    line
}

fn parse_waybar_css(text: &str, out: &mut HashMap<String, RgbColor>) {
    for line in text.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("@define-color ") {
            let rest = rest.trim_end_matches(';').trim();
            let mut parts = rest.splitn(2, char::is_whitespace);
            if let (Some(name), Some(val)) = (parts.next(), parts.next()) {
                if let Some(color) = RgbColor::parse(val) {
                    out.entry(name.trim().to_lowercase()).or_insert(color);
                }
            }
        }
    }
}

fn parse_alacritty_toml(text: &str, out: &mut HashMap<String, RgbColor>) {
    let mut section = String::new();
    for line in text.lines() {
        let clean = strip_toml_comment(line).trim();
        if clean.starts_with('[') && clean.ends_with(']') {
            section = clean[1..clean.len() - 1].trim().to_lowercase();
            continue;
        }
        let Some((k, v)) = clean.split_once('=') else {
            continue;
        };
        let key = k.trim().to_lowercase();
        let Some(color) = RgbColor::parse(v) else {
            continue;
        };
        if section.ends_with("primary")
            || section.ends_with("normal")
            || section.ends_with("bright")
        {
            out.entry(key).or_insert(color);
        }
    }
}

fn parse_hyprland_conf(text: &str, out: &mut HashMap<String, RgbColor>) {
    for line in text.lines() {
        let clean = line.split('#').next().unwrap_or(line).trim();
        let Some((k, v)) = clean.split_once('=') else {
            continue;
        };
        let key = k.trim().to_lowercase();
        // Grab first rgb(...) / rgba(...) token on the right-hand side.
        let token = v.split_whitespace().next().unwrap_or(v);
        if let Some(color) = RgbColor::parse(token) {
            if key.contains("active_border") || key.contains("activeborder") {
                out.entry("active_border".to_string()).or_insert(color);
            } else if key.contains("inactive_border") {
                out.entry("border".to_string()).or_insert(color);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    #[test]
    fn parses_omarchy_theme_files_and_gracefully_falls_back() {
        let tmp = TempDir::new().unwrap();
        let theme_dir = tmp.path().join("catppuccin-mocha");
        fs::create_dir_all(&theme_dir).unwrap();

        fs::write(
            theme_dir.join("colors.toml"),
            r##"
accent = "#89b4fa"
background = "#1e1e2e"
foreground = "#cdd6f4"
color1 = "#f38ba8"
color2 = "#a6e3a1"
color3 = "#f9e2af"
"##,
        )
        .unwrap();
        fs::write(
            theme_dir.join("hyprland.conf"),
            "general {\n  col.active_border = rgba(89b4faee) rgba(cba6f7ee) 45deg\n}\n",
        )
        .unwrap();

        let theme = OmarchyTheme::load_from_dir(&theme_dir).unwrap();
        assert!(theme.detected);
        assert!(theme.is_dark);
        assert_eq!(theme.theme_name.as_deref(), Some("catppuccin-mocha"));
        assert_eq!(theme.background_hex, "#1e1e2e");
        assert_eq!(theme.accent_hex, "#89b4fa");
        assert_eq!(theme.border_hex, "#89b4fa");
        assert_eq!(theme.critical_hex, "#f38ba8");

        // Missing dir returns None; fallback is valid.
        assert!(OmarchyTheme::load_from_dir(&tmp.path().join("missing")).is_none());
        let fb = OmarchyTheme::fallback_dark();
        assert!(!fb.detected);
        assert!(fb.is_dark);
    }

    #[test]
    fn parses_waybar_css_and_alacritty_toml_when_colors_toml_absent() {
        let tmp = TempDir::new().unwrap();
        let dir = tmp.path().join("nord");
        fs::create_dir_all(&dir).unwrap();
        fs::write(
            dir.join("waybar.css"),
            "@define-color background #2e3440;\n@define-color foreground #eceff4;\n",
        )
        .unwrap();
        fs::write(
            dir.join("alacritty.toml"),
            "[colors.normal]\nred = '#bf616a'\ngreen = '#a3be8c'\nblue = '#81a1c1'\n",
        )
        .unwrap();
        let theme = OmarchyTheme::load_from_dir(&dir).unwrap();
        assert_eq!(theme.background_hex, "#2e3440");
        assert_eq!(theme.foreground_hex, "#eceff4");
        assert_eq!(theme.accent_hex, "#81a1c1");
        assert_eq!(theme.critical_hex, "#bf616a");
    }

    #[test]
    fn resolves_both_daemonarchy_and_omarchy_candidate_theme_dirs() {
        let tmp = TempDir::new().unwrap();
        let candidates = OmarchyTheme::candidate_theme_dirs_in(tmp.path());
        assert_eq!(candidates.len(), 2);
        assert!(candidates
            .iter()
            .any(|p| p.ends_with("daemonarchy/current/theme")));
        assert!(candidates
            .iter()
            .any(|p| p.ends_with("omarchy/current/theme")));

        let daemonarchy_dir = tmp.path().join("daemonarchy/current/theme");
        fs::create_dir_all(&daemonarchy_dir).unwrap();
        fs::write(
            daemonarchy_dir.join("colors.toml"),
            "background = \"#16161e\"\nforeground = \"#c0caf5\"\naccent = \"#ab2b28\"\n",
        )
        .unwrap();
        let loaded = candidates
            .iter()
            .find_map(|dir| OmarchyTheme::load_from_dir(dir))
            .unwrap();
        assert!(loaded.detected);
        assert_eq!(loaded.accent_hex, "#ab2b28");
    }
}
