# Roadmap

This page says where Cupo stands and where it goes. Cupo is a macOS app only. It is a plan, not a promise of dates, and it changes as the work does.

## Where Cupo stands

| Area | State | Notes |
| --- | --- | --- |
| macOS app (Swift) | Built from source; version 1.0.0 not yet released | The features described in the README are implemented in `Sources/`, with Swift Testing suites in `Tests/`. The bundle is signed ad hoc. It needs macOS 26. |
| Declarative provider format | Format final (schema 1); production provider for 9 shipped definitions | `providers/SCHEMA.md` is normative. All 30 definitions have conformance cases and are `experimental`. A production schema-1 `DeclarativeProvider` reads the nine shipped definitions (Synthetic, DeepInfra, StepFun, Resemble AI, Vercel AI Gateway, Z.AI, Hyperbolic, xAI prepaid credit and Novita AI balance) through `ProviderEnvironment`, with keychain-backed API keys and conformance tests that run the checked-in cases through the production provider. The remaining definitions still need production coverage and product integration. |
| Verified providers | None among the definitions | No definition is marked `verified`. The data source of the built-in GitHub Copilot reader was checked on the owner’s Mac. |
| Agents tracked by hand | Available in the macOS app | The custom agent, the Gemini app and eight templates take windows entered by hand. A service that can be read only with browser cookies or a password is tracked by hand, because Cupo reads neither. |

## Where Cupo goes next

None of these has a date.

1. **Provider definitions.** A production schema-1 `DeclarativeProvider` now reads the nine shipped definitions (Synthetic, DeepInfra, StepFun, Resemble AI, Vercel AI Gateway, Z.AI, Hyperbolic, xAI prepaid credit and Novita AI balance), and their checked-in conformance cases run through the production provider in tests. Next: expand production coverage to the remaining definitions, keep embedded definitions current, and verify experimental definitions against real accounts, following `docs/PROVIDERS-CONTRIBUTING.md`. Publication remains subject to the owner’s approval.

## Funding

Cupo is free for everyone. Financial contributions are voluntary ("pay what you want"). They fund continued development of the macOS app. See [SUPPORT.md](SUPPORT.md).

## What this roadmap does not promise

- No date for version 1.0.0.
- No guarantee that a given service will be covered. A vendor can stop publishing a usage source or change it without notice, and some endpoints that the macOS app reads are undocumented (see the README).
- The design rules in `providers/SCHEMA.md` stay in force: Cupo does not read browser cookies and does not ask for passwords.
