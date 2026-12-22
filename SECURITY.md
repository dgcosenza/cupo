# Security Policy

## Supported versions

Cupo has not published a release yet. Until version 1.0.0 is released, security fixes are made on the main branch only.

## Reporting a vulnerability privately

Please do not report a vulnerability in a public issue, a pull request, a discussion or a chat. Use GitHub's private vulnerability reporting:

1. Open the repository at https://github.com/OWNER/REPO. [PLACEHOLDER: replace OWNER and REPO with the repository path before publication.]
2. Select the Security tab, then choose Report a vulnerability.
3. Describe the problem, the Cupo version or commit it affects, the steps that reproduce it, and its impact.

Do not include a real key, token, e-mail address, account identifier, or a file from a real sign-in folder in the report. If a reproduction needs such a value, describe its shape and use an invented one.

The maintainers will confirm receipt, keep you informed while they investigate, and agree a date for public disclosure with you once a fix is available. Tell them if you would like to be credited.

## Scope

In scope, because these parts handle other people's data:

- **Sign-in tokens and API keys.** Reading the sign-in files and keychain items of other tools, read-only. Holding a token in memory for one request. Sending a token only to the hosts that the provider's documentation lists. Never writing to another tool's files or keychain items.
- **The sandbox that confines helper tools.** The macOS sandbox profile around each command-line tool that Cupo starts, and any way for such a tool to read, list or change the protected folders, or any other file that it should not reach.
- **Provider definitions and their host rules.** Any definition, interpreter or request path that sends a secret to a host other than the one the definition names, places a secret in a URL, or stores or logs a secret. The rules are in providers/SCHEMA.md.
- **Local data files.** The permissions of the data folder and its files, and any way for a damaged or hostile file to delete or overwrite data that Cupo does not own.
- **Build and CI files**, where a change could expose a secret.

Out of scope:

- Vulnerabilities in the tools that Cupo reads, or in the services of the providers. Report those to the vendor. How Cupo handles their output is in scope.
- Wrong usage figures with no security effect. Use a normal bug report for those.
- An attacker who already runs code as your user on your Mac, because such code can read the same files without Cupo.

## What Cupo never does

- **No telemetry.** Cupo has no analytics, no crash reporting and no update check. Its own code sends requests only to the usage endpoints that the documentation lists for each provider. The tools that it starts make whatever requests they make themselves.
- **No browser cookie jar.** Cupo does not keep cookies and does not read Safari, Chrome, or any other browser.
- **No passwords.** Cupo never asks for a password and never enters one.
- **Tokens stay in memory.** A sign-in token of another tool is held in a local variable for one request. It is not stored, cached or logged. Once declarative providers are available, an API key entered for one is the only secret that Cupo stores. providers/SCHEMA.md specifies that it is kept only in the macOS keychain, under Cupo's own item, and deleted with its agent. Outside macOS, the planned command-line key store keeps such keys in a file with mode 0600 until a platform secret store is added. That file is in scope.

## Limits of this policy

The command-line tool for other systems is not in the repository yet. This policy applies to it when it is added. Cupo is independent software and is not affiliated with the providers it reads.
