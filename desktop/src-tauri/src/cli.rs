//! CLI argument parser for the Cupo Tauri v2 desktop shell.

use std::path::PathBuf;

/// Launch flags understood by the `cupo` desktop binary.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct CliOptions {
    /// Start in 13-agent deterministic Demo Mode (`--demo` or `CUPO_DEMO=1`).
    pub demo: bool,
    /// Start minimized to the system tray / Waybar without showing or focusing the main window (`--tray`).
    pub tray: bool,
    /// Open the floating 360x540 popover on launch (`--popover`).
    pub popover: bool,
    /// Toggle the floating 360x540 popover on a running instance (`--toggle-popover`).
    pub toggle_popover: bool,
    /// Optional custom Cupo data directory (`--data-dir <path>`).
    pub data_dir: Option<PathBuf>,
}

impl CliOptions {
    /// Parses CLI arguments (excluding argv[0]) and `CUPO_DEMO` environment variable.
    pub fn from_env() -> Self {
        let mut opts = Self::parse_args(std::env::args().skip(1));
        if !opts.demo {
            if let Ok(val) = std::env::var("CUPO_DEMO") {
                let lower = val.trim().to_ascii_lowercase();
                if matches!(lower.as_str(), "1" | "true" | "yes" | "on") {
                    opts.demo = true;
                }
            }
        }
        opts
    }

    /// Parses an iterator of CLI flags (excluding argv[0]).
    pub fn parse_args<I, S>(args: I) -> Self
    where
        I: IntoIterator<Item = S>,
        S: AsRef<str>,
    {
        let mut opts = Self::default();
        let mut iter = args.into_iter();
        while let Some(raw) = iter.next() {
            let arg = raw.as_ref();
            match arg {
                "--demo" => opts.demo = true,
                "--tray" | "--minimized" => opts.tray = true,
                "--popover" => opts.popover = true,
                "--toggle-popover" => opts.toggle_popover = true,
                "--data-dir" => {
                    if let Some(next) = iter.next() {
                        let val = next.as_ref().trim();
                        if !val.is_empty() {
                            opts.data_dir = Some(PathBuf::from(val));
                        }
                    }
                }
                _ => {
                    if let Some(rest) = arg.strip_prefix("--data-dir=") {
                        let val = rest.trim();
                        if !val.is_empty() {
                            opts.data_dir = Some(PathBuf::from(val));
                        }
                    }
                }
            }
        }
        opts
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_all_desktop_flags() {
        let opts = CliOptions::parse_args([
            "--demo",
            "--tray",
            "--toggle-popover",
            "--data-dir",
            "/tmp/cupo-data",
        ]);
        assert!(opts.demo);
        assert!(opts.tray);
        assert!(opts.toggle_popover);
        assert!(!opts.popover);
        assert_eq!(opts.data_dir, Some(PathBuf::from("/tmp/cupo-data")));

        let eq = CliOptions::parse_args(["--popover", "--data-dir=/var/lib/cupo"]);
        assert!(eq.popover);
        assert_eq!(eq.data_dir, Some(PathBuf::from("/var/lib/cupo")));
    }
}
