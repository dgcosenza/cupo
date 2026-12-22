# Roadmap

This page says where Cupo stands and where it goes. It is a plan, not a promise of dates, and it changes as the work does.

## Where Cupo stands

| Area | State | Notes |
| --- | --- | --- |
| macOS app (Swift) | Built from source; version 1.0.0 not yet released | The features described in the README are implemented in `Sources/`, with Swift Testing suites in `Tests/`. The bundle is signed ad hoc. It needs macOS 26. |
| Linux (Hyprland / Omarchy / CachyOS) & Windows 11 app (Rust + Tauri v2) | Built from source in `desktop/`; 3-platform CI active | Shares the same 44-provider catalog, local token ledger, forecast math, backup format, and privacy guarantees as macOS. Includes native Waybar (`cupo-probe --waybar`), floating `360×540` popover, Omarchy dynamic theme watcher, Arch/CachyOS `PKGBUILD`, and Windows 11 Credential Manager + PerMonitorV2 support. See [docs/LINUX-HYPRLAND.md](docs/LINUX-HYPRLAND.md) and [docs/WINDOWS.md](docs/WINDOWS.md). |
| Declarative provider format | Format final (schema 1); all 30 definitions run in Rust conformance suites; 9 shipped definitions integrated in Swift | `providers/SCHEMA.md` is normative. All 30 definitions have conformance cases and are `experimental`. In `desktop/crates/cupo-providers`, all 30 schema-1 definitions run through the production Rust evaluator. In Swift, the nine shipped definitions run through `DeclarativeProvider`. |
| Verified providers | None among the definitions | No definition is marked `verified`. The data source of the built-in GitHub Copilot reader was checked on the owner’s Mac. |
| Agents tracked by hand | Available on macOS, Linux, and Windows | The custom agent, the Gemini app and the 11 templates take windows entered by hand. Cupo does not read browser cookies. |

## Where Cupo goes next

None of these has a date.

1. **Provider definitions.** Expand Swift production coverage to match all 30 definitions already wired in `desktop/crates/cupo-providers`, keep embedded definitions current, and verify experimental definitions against real accounts, following `docs/PROVIDERS-CONTRIBUTING.md`. Publication remains subject to the owner’s approval.
2. **Packaged releases.** Cut signed/checksummed 1.0.0 release bundles across macOS (`.zip`), Linux (`.deb`, `.AppImage`, AUR/CachyOS `PKGBUILD`), and Windows 11 (`.nsis`, `.msi`).

## Funding

Cupo is free for everyone. Financial contributions are voluntary ("pay what you want"). They fund continued development of Cupo. See [SUPPORT.md](SUPPORT.md).

## What this roadmap does not promise

- No date for version 1.0.0.
- No guarantee that a given service will be covered. A vendor can stop publishing a usage source or change it without notice, and some endpoints that Cupo reads are undocumented (see the README).
- The design rules in `providers/SCHEMA.md` stay in force: Cupo does not read browser cookies and does not ask for passwords.
