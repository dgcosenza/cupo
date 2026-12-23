import Foundation

// CONTRACT FILE — shared by every target. Additive changes only.

/// One user-editable override of a provider’s data source (shown under "Data Source" in the editor).
public struct ProviderSettingField: Sendable, Hashable, Identifiable {
    /// Key into `AgentAccount.settings`.
    public var key: String
    public var label: String
    /// Shown as the text field’s placeholder; describes the default.
    public var placeholder: String
    public var help: String

    public var id: String { key }

    public init(key: String, label: String, placeholder: String, help: String) {
        self.key = key
        self.label = label
        self.placeholder = placeholder
        self.help = help
    }
}

/// A vendor’s own mark, drawn by the interface as a vector when it reads better than any SF Symbol. The artwork of
/// each mark lives in the interface; the contract only names it.
public enum AgentMark: String, Sendable, Equatable, CaseIterable {
    /// xAI’s Grok mark: the G the Grok icon shows, crossed by its long slash, as grok.com publishes it.
    case xAI
    /// Meta Muse Code’s mark: the Meta infinity loop paired with the Muse spark.
    case metaMuse
}

/// Static, UI-facing description of a provider. Lives in Core so the UI never
/// depends on provider implementations.
public struct ProviderDescriptor: Sendable, Identifiable {
    public var kind: ProviderKind
    public var displayName: String
    public var vendor: String
    /// One sentence describing what Cupo shows for this agent.
    public var summary: String
    /// Short list of the windows this agent has, e.g. "5-hour · Weekly".
    public var windowSummary: String
    /// SF Symbol used when no installed app icon can be borrowed.
    public var fallbackSymbol: String
    /// A drawn mark shown in place of `fallbackSymbol` when the vendor’s own logo reads better.
    public var mark: AgentMark? = nil
    /// Default tint as `#RRGGBB`.
    public var tintHex: String
    /// Bundle identifiers of apps whose icon represents this agent, in preference order.
    public var appBundleIdentifiers: [String]
    /// Plain-language description of where the numbers come from. Shown in the editor and in Settings.
    public var dataSourceNote: String
    /// What the user should do when Cupo reports "needs sign-in".
    public var signInHint: String
    /// The provider’s own usage page, when one exists.
    public var usagePageURL: URL?
    public var settingsFields: [ProviderSettingField]
    /// How this agent's windows behave: when they start, what they cover, when they reset.
    /// Shown with the data-source note.
    public var windowsNote: String
    /// `true` when nothing can be read automatically and the user enters the windows by hand
    /// (the custom agent). The editor then offers the windows editor.
    public var isManuallyTracked: Bool
    /// Schema-1 definition id when this catalogue entry is built from `providers/definitions/<id>.json`.
    public var definitionID: String? = nil

    public var id: String { kind.rawValue }

    /// A copy of this descriptor tagged with the checked-in definition it ships.
    public func identified(as definitionID: String) -> ProviderDescriptor {
        var copy = self
        copy.definitionID = definitionID
        return copy
    }
}

/// Setting keys understood by the built-in providers.
public enum ProviderSettingKey {
    /// Tool home directory override (Codex, Gemini CLI, Grok Build).
    public static let homePath = "homePath"
    /// Path to the tool’s executable (Claude Code, Codex, Antigravity, Gemini CLI, Grok Build).
    public static let cliPath = "cliPath"
    /// Keychain service name holding the Claude Code credentials.
    public static let keychainService = "keychainService"
    /// Path to a Claude Code `.credentials.json` file used instead of the keychain.
    public static let credentialsPath = "credentialsPath"
    /// Grok Bot application-support directory.
    public static let supportPath = "supportPath"
    /// Path to OpenCode’s SQLite database.
    public static let databasePath = "databasePath"
    /// Path to an env-style file (`NAME=value` lines) holding the provider keys OpenCode is run with.
    public static let keysFilePath = "keysFilePath"
    /// A token budget per calendar day, e.g. `5M`, `250k` or `1000000`. Empty means no budget.
    public static let dailyTokenBudget = "dailyTokenBudget"
    /// A token budget per calendar week. Empty means no budget.
    public static let weeklyTokenBudget = "weeklyTokenBudget"
    /// On a hand-maintained account: the identifier of the `AgentTemplate` it was created from. The interface
    /// uses it to show the tool’s own icon and its usage page. Never shown as an editable field.
    public static let templateID = "templateID"
    /// The team identifier required by some declarative providers, such as xAI prepaid credit.
    public static let teamID = "teamId"
    /// Custom configuration directory override (Muse Code).
    public static let configDir = "configDir"
    /// Custom executable path override (Muse Code).
    public static let binaryPath = "binaryPath"
    /// Optional plan name override shown during manual tracking before live sign-in (Muse Code).
    public static let planName = "planName"
}

public enum ProviderCatalog {
    /// Every provider, in the order shown in the "Add Agent" gallery.
    public static let all: [ProviderDescriptor] = {
        var providers: [ProviderDescriptor] = [
            claudeCode, codex, antigravity, geminiApp, geminiCLI, grokBuild, grokBot, openCode, gitHubCopilot, museCode, openRouter, deepSeek,
            moonshot, siliconFlow,
            synthetic.identified(as: "synthetic"),
            deepInfra.identified(as: "deepinfra"),
            stepFun.identified(as: "stepfun"),
            resembleAI.identified(as: "resemble-ai"),
            vercelAIGateway.identified(as: "vercel-ai-gateway"),
            zai.identified(as: "zai"),
            hyperbolic.identified(as: "hyperbolic"),
            xaiPrepaidBalance.identified(as: "xai-prepaid-balance"),
            novita.identified(as: "novita"),
        ]
        providers.append(contentsOf: DeclarativeCatalogAdditions.descriptors)
        providers.append(manual)
        return providers
    }()

    public static func descriptor(for kind: ProviderKind) -> ProviderDescriptor {
        if let descriptor = all.first(where: { $0.kind == kind }) {
            return descriptor
        }
        preconditionFailure("ProviderCatalog has no descriptor for \(kind.rawValue)")
    }

    public static let claudeCode = ProviderDescriptor(
        kind: .claudeCode,
        displayName: "Claude Code",
        vendor: "Anthropic",
        summary: "5-hour session and weekly limits of your Claude plan.",
        windowSummary: "5-hour · Weekly",
        fallbackSymbol: "staroflife.fill",
        tintHex: "#D97757",
        appBundleIdentifiers: ["com.anthropic.claudefordesktop"],
        dataSourceNote: "Reads the Claude Code sign-in from the macOS keychain and asks api.anthropic.com for your current usage. The token is used in memory only and is never stored or logged.",
        signInHint: "Open Claude Code (or run `claude`) to sign in again.",
        usagePageURL: URL(string: "https://claude.ai/settings/usage"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Claude Code-credentials",
                help: "Name of the keychain item that holds the Claude Code sign-in."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.credentialsPath,
                label: "Credentials file",
                placeholder: "Not used (keychain)",
                help: "Optional path to a .credentials.json file to read instead of the keychain."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.cliPath,
                label: "Claude executable",
                placeholder: "Detected automatically",
                help: "Path to the `claude` executable used to renew an expired session."
            ),
        ],
        windowsNote: "The 5-hour window starts with your first request after the previous one has ended, and resets five hours later. The weekly limit resets at a fixed time each week.",
        isManuallyTracked: false
    )

    public static let codex = ProviderDescriptor(
        kind: .codex,
        displayName: "Codex",
        vendor: "OpenAI",
        summary: "5-hour and weekly limits of your ChatGPT plan in Codex.",
        windowSummary: "5-hour · Weekly",
        fallbackSymbol: "chevron.left.forwardslash.chevron.right",
        tintHex: "#10A37F",
        appBundleIdentifiers: ["com.openai.codex", "com.openai.chat"],
        dataSourceNote: "Reads the Codex sign-in from ~/.codex/auth.json and asks chatgpt.com for your Codex rate limits. If the session has expired, Cupo asks the Codex CLI itself for the numbers so the CLI renews its own session.",
        signInHint: "Run `codex login` to sign in again.",
        usagePageURL: URL(string: "https://chatgpt.com/codex/settings/usage"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.homePath,
                label: "Codex home",
                placeholder: "~/.codex",
                help: "Directory that contains auth.json. Use this to track a second Codex profile."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.cliPath,
                label: "Codex executable",
                placeholder: "Detected automatically",
                help: "Path to the `codex` executable used when the stored session has expired."
            ),
        ],
        windowsNote: "The 5-hour window starts with your first request after the previous one has ended, and resets five hours later. The weekly limit runs for seven days from its own start.",
        isManuallyTracked: false
    )

    public static let antigravity = ProviderDescriptor(
        kind: .antigravity,
        displayName: "Antigravity",
        vendor: "Google",
        summary: "5-hour and weekly limits for Google’s Gemini agents and for the Claude and GPT agents it also runs.",
        windowSummary: "5-hour · Weekly — Gemini agents, Claude and GPT agents",
        fallbackSymbol: "atom",
        tintHex: "#6C5CE7",
        appBundleIdentifiers: ["com.google.antigravity"],
        dataSourceNote: "Runs the official Antigravity CLI (`agy -p \"/usage\"`), which reports your quota without starting an agent turn or spending quota. Cupo never reads the Antigravity token.",
        signInHint: "Open Antigravity or run `agy` to sign in again.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.cliPath,
                label: "Antigravity CLI",
                placeholder: "Detected automatically",
                help: "Path to the `agy` executable."
            ),
        ],
        windowsNote: "Antigravity runs Google’s own agents and agents from other vendors, and limits them separately: the Gemini agents share one 5-hour window and one weekly limit, and the Claude and GPT agents share another pair. A 5-hour window starts with your first request; while a weekly limit is exhausted, its 5-hour window does not apply.",
        isManuallyTracked: false
    )

    public static let geminiApp = ProviderDescriptor(
        kind: .geminiApp,
        displayName: "Gemini",
        vendor: "Google",
        summary: "5-hour and weekly chat limits of the Gemini app.",
        windowSummary: "5-hour · Weekly (chat)",
        fallbackSymbol: "sparkle",
        tintHex: "#4E8DF5",
        appBundleIdentifiers: ["com.google.GeminiMacOS"],
        dataSourceNote: "Reads Gemini’s Usage page using your signed-in Chrome session on this Mac. Cookies are decrypted in memory, sent only to gemini.google.com, and never stored or logged.",
        signInHint: "Sign in at gemini.google.com in Chrome, then refresh.",
        usagePageURL: URL(string: "https://gemini.google.com/usage"),
        settingsFields: [],
        windowsNote: "Gemini’s chat limit refreshes every five hours until the weekly limit is reached. These limits are separate from Antigravity’s agent limits. Google shows the current figures in Gemini under Settings, Usage Limits.",
        isManuallyTracked: false
    )

    public static let geminiCLI = ProviderDescriptor(
        kind: .geminiCLI,
        displayName: "Gemini CLI",
        vendor: "Google",
        summary: "Per-model quota of Gemini CLI when signed in with a Google account.",
        windowSummary: "Per-model quota",
        fallbackSymbol: "terminal.fill",
        tintHex: "#1A73E8",
        appBundleIdentifiers: [],
        dataSourceNote: "Reads the Gemini CLI sign-in from ~/.gemini/oauth_creds.json, renews the short-lived Google access token in memory exactly as the CLI does, and asks Google’s Code Assist service for your per-model quota. Nothing is written back to disk.",
        signInHint: "Run `gemini` and sign in with Google.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.homePath,
                label: "Gemini home",
                placeholder: "~/.gemini",
                help: "Directory that contains oauth_creds.json."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.cliPath,
                label: "Gemini executable",
                placeholder: "Detected automatically",
                help: "Path to the `gemini` executable. Cupo reads the CLI’s public OAuth client from its install folder."
            ),
        ],
        windowsNote: "Each model has its own request quota. Models that share a quota are shown together.",
        isManuallyTracked: false
    )

    public static let grokBuild = ProviderDescriptor(
        kind: .grokBuild,
        displayName: "Grok Build",
        vendor: "xAI",
        summary: "Weekly credit usage of your Grok plan.",
        windowSummary: "Weekly",
        fallbackSymbol: "hammer.fill",
        mark: .xAI,
        tintHex: "#475569",
        appBundleIdentifiers: [],
        dataSourceNote: "Reads the Grok CLI sign-in from ~/.grok/auth.json and asks the Grok CLI service (cli-chat-proxy.grok.com) for your weekly credit usage. If the session has expired, Cupo runs `grok models` so the official CLI renews it.",
        signInHint: "Run `grok login` to sign in again.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.homePath,
                label: "Grok home",
                placeholder: "~/.grok",
                help: "Directory that contains auth.json."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.cliPath,
                label: "Grok executable",
                placeholder: "Detected automatically",
                help: "Path to the `grok` executable used to renew an expired session."
            ),
        ],
        windowsNote: "Grok meters usage as credits over a weekly period that all Grok products draw from.",
        isManuallyTracked: false
    )

    public static let grokBot = ProviderDescriptor(
        kind: .grokBot,
        displayName: "Grok Bot",
        vendor: "xAI",
        summary: "Weekly usage as last reported by the Grok Bot app.",
        windowSummary: "Weekly",
        fallbackSymbol: "cpu",
        tintHex: "#0F766E",
        appBundleIdentifiers: ["com.anysphere.sand"],
        dataSourceNote: "Reads the weekly-usage cache that the Grok Bot app keeps in ~/Library/Application Support/Grok Bot. No network request is made, so the reading is as fresh as the app’s own last update.",
        signInHint: "Open Grok Bot and sign in.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.supportPath,
                label: "Grok Bot data folder",
                placeholder: "~/Library/Application Support/Grok Bot",
                help: "Folder where the Grok Bot app stores its data."
            ),
        ],
        windowsNote: "Grok Bot reports one weekly allowance and the time it resets.",
        isManuallyTracked: false
    )

    public static let openCode = ProviderDescriptor(
        kind: .openCode,
        displayName: "OpenCode",
        vendor: "OpenCode",
        summary: "Tokens and cost recorded by OpenCode, the allowance of its OpenRouter key, and your own budgets.",
        windowSummary: "Usage · Provider allowance · Budgets",
        fallbackSymbol: "curlybraces",
        tintHex: "#6B7280",
        appBundleIdentifiers: [],
        dataSourceNote: "Reads token counts and cost from OpenCode’s own database on this Mac, read-only, with the system’s sqlite3 tool. When an OpenRouter key is saved for OpenCode, Cupo also asks openrouter.ai what that key has left. The key is used in memory only. Nothing else is read or sent.",
        signInHint: "Run `opencode` once so that it creates its database.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.dailyTokenBudget,
                label: "Daily token budget",
                placeholder: "None",
                help: "Optional. A number of tokens per day, such as 5M or 250k. Cupo then shows how much of it today’s sessions have used."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.weeklyTokenBudget,
                label: "Weekly token budget",
                placeholder: "None",
                help: "Optional. A number of tokens per week, such as 100M."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.databasePath,
                label: "OpenCode database",
                placeholder: "~/.local/share/opencode/opencode.db",
                help: "Path to OpenCode’s database file."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.keysFilePath,
                label: "Provider keys file",
                placeholder: "~/.config/opencode/keys.env",
                help: "Optional. A file of NAME=value lines that holds OPENROUTER_API_KEY. When it holds no key, ~/.config/opencode/keys.env and then OpenCode’s own saved credentials are tried."
            ),
        ],
        windowsNote: "OpenCode sets no usage windows of its own: the limits come from the provider behind each model. Cupo shows what OpenCode recorded, the daily allowance of OpenRouter’s free models when OpenCode used one of them today, and the daily or weekly token budget you set.",
        isManuallyTracked: false
    )

    public static let gitHubCopilot = ProviderDescriptor(
        kind: .gitHubCopilot,
        displayName: "GitHub Copilot",
        vendor: "GitHub",
        summary: "Monthly allowances for chat, completions and premium requests.",
        windowSummary: "Monthly",
        fallbackSymbol: "chevron.left.forwardslash.chevron.right",
        tintHex: "#6E40C9",
        appBundleIdentifiers: [],
        dataSourceNote: "Asks the GitHub CLI (`gh`) for the token of the account it is signed in to, and asks api.github.com what that account’s Copilot allowances have left. The token is used in memory only. Nothing else is read or sent.",
        signInHint: "Install the GitHub CLI and run `gh auth login`.",
        usagePageURL: URL(string: "https://github.com/settings/copilot"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.cliPath,
                label: "GitHub CLI",
                placeholder: "gh",
                help: "Path to the `gh` command. Leave empty to find it automatically."
            ),
        ],
        windowsNote: "Copilot’s allowances renew at the start of each month (UTC). Cupo shows every allowance your plan limits: chat messages, code completions and premium requests.",
        isManuallyTracked: false
    )

    public static let museCode = ProviderDescriptor(
        kind: .museCode,
        displayName: "Muse Code",
        vendor: "Meta",
        summary: "5-hour and weekly limits of your Meta Muse Code plan.",
        windowSummary: "5-hour · Weekly",
        fallbackSymbol: "sparkles",
        mark: .metaMuse,
        tintHex: "#0668E1",
        appBundleIdentifiers: [],
        dataSourceNote: "Reads your `muse login` device-code session from ~/.config/muse, the macOS keychain (`ai.meta.dev.credentials`), or environment variables and queries api.meta.ai in memory only. Falls back to `muse usage`, local session logs, or manual tracking when signed out.",
        signInHint: "Run `muse login` to sign in with a device-code session (`dca:` token), or track usage manually until signed in.",
        usagePageURL: URL(string: "https://dev.meta.ai"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.configDir,
                label: "Muse config directory",
                placeholder: "~/.config/muse",
                help: "Optional directory containing auth.json, credentials.json, or settings.json."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.binaryPath,
                label: "Muse executable",
                placeholder: "Detected automatically",
                help: "Optional path to the `muse` CLI executable."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.planName,
                label: "Plan (optional)",
                placeholder: "Everyday, High, Power, Maximum, Contributor, Free",
                help: "Optional plan name shown during manual tracking; live sign-in overrides this automatically."
            ),
        ],
        windowsNote: "Muse Code meters usage over a rolling 5-hour window and optional weekly limits. When signed out, you can track usage manually and Cupo upgrades automatically as soon as you run `muse login`.",
        isManuallyTracked: false
    )


    public static let openRouter = ProviderDescriptor(
        kind: .openRouter,
        displayName: "OpenRouter",
        vendor: "OpenRouter",
        summary: "Experimental. Spending limit, usage and credit of an OpenRouter API key.",
        windowSummary: "Key limit",
        fallbackSymbol: "key",
        tintHex: "#6366F1",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an OpenRouter API key from the macOS keychain and asks openrouter.ai what that key has left. The key is used in memory only. Nothing else is read or sent.",
        signInHint: "Save an OpenRouter API key in the keychain to use this agent.",
        usagePageURL: URL(string: "https://openrouter.ai/settings/credits"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo OpenRouter API key",
                help: "Name of the keychain item that holds the OpenRouter API key."
            ),
        ],
        windowsNote: "The key’s own spending limit becomes a window when the key has one. Credit and usage are shown as facts.",
        isManuallyTracked: false
    )

    public static let deepSeek = ProviderDescriptor(
        kind: .deepSeek,
        displayName: "DeepSeek",
        vendor: "DeepSeek",
        summary: "Experimental. Balance of a DeepSeek API account.",
        windowSummary: "Balance",
        fallbackSymbol: "cpu",
        tintHex: "#2563EB",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a DeepSeek API key from the macOS keychain and asks api.deepseek.com for the account balance. The key is used in memory only. Nothing else is read or sent.",
        signInHint: "Save a DeepSeek API key in the keychain to use this agent.",
        usagePageURL: URL(string: "https://platform.deepseek.com/"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo DeepSeek API key",
                help: "Name of the keychain item that holds the DeepSeek API key."
            ),
        ],
        windowsNote: "No usage window is reported; the account balance is shown as facts.",
        isManuallyTracked: false
    )

    public static let moonshot = ProviderDescriptor(
        kind: .moonshot,
        displayName: "Moonshot AI",
        vendor: "Moonshot AI",
        summary: "Experimental. Balance of your Moonshot AI (Kimi platform) account.",
        windowSummary: "Balance",
        fallbackSymbol: "moon.stars.fill",
        tintHex: "#1E293B",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a Moonshot API key from the macOS keychain and asks api.moonshot.ai for your account balance. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a Moonshot API key to the macOS keychain.",
        usagePageURL: URL(string: "https://platform.moonshot.ai/"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Moonshot API key",
                help: "Name of the macOS keychain generic-password item that holds your Moonshot API key."
            ),
        ],
        windowsNote: "Moonshot AI reports an account balance, not a time window. Cupo shows the available, voucher and cash balances and flags attention when the available balance is not positive.",
        isManuallyTracked: false
    )

    public static let siliconFlow = ProviderDescriptor(
        kind: .siliconFlow,
        displayName: "SiliconFlow",
        vendor: "SiliconFlow",
        summary: "Experimental. Balance and account status of your SiliconFlow account.",
        windowSummary: "Balance",
        fallbackSymbol: "drop.fill",
        tintHex: "#7C3AED",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a SiliconFlow API key from the macOS keychain and asks api.siliconflow.com for your account information. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a SiliconFlow API key to the macOS keychain.",
        usagePageURL: URL(string: "https://cloud.siliconflow.com/"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo SiliconFlow API key",
                help: "Name of the macOS keychain generic-password item that holds your SiliconFlow API key."
            ),
        ],
        windowsNote: "SiliconFlow reports an account balance and status, not a time window. Cupo shows the balance, charge balance, total balance and status, and flags attention when the status is not normal.",
        isManuallyTracked: false
    )

    public static let synthetic = ProviderDescriptor(
        kind: .synthetic,
        displayName: "Synthetic",
        vendor: "Synthetic",
        summary: "Experimental. Subscription quota and renewal time reported by the Synthetic API.",
        windowSummary: "Quota",
        fallbackSymbol: "square.stack.3d.up",
        tintHex: "#374151",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a Synthetic API key from the macOS keychain and asks api.synthetic.new for your subscription quota. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a Synthetic API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Synthetic API key",
                help: "Name of the macOS keychain generic-password item that holds your Synthetic API key."
            ),
        ],
        windowsNote: "Synthetic reports a subscription quota with the used and remaining amounts shown in the window note.",
        isManuallyTracked: false
    )

    public static let deepInfra = ProviderDescriptor(
        kind: .deepInfra,
        displayName: "DeepInfra balance",
        vendor: "DeepInfra",
        summary: "Experimental. Funds ready to spend and recent usage on a DeepInfra account.",
        windowSummary: "Balance",
        fallbackSymbol: "creditcard",
        tintHex: "#0F6FFF",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a DeepInfra API key from the macOS keychain and asks api.deepinfra.com for your account balance. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a DeepInfra API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo DeepInfra API key",
                help: "Name of the macOS keychain generic-password item that holds your DeepInfra API key."
            ),
        ],
        windowsNote: "DeepInfra reports account balance facts, not a time window. The vendor states no currency for these values.",
        isManuallyTracked: false
    )

    public static let stepFun = ProviderDescriptor(
        kind: .stepFun,
        displayName: "StepFun",
        vendor: "StepFun",
        summary: "Experimental. Available balance and account totals on a StepFun account.",
        windowSummary: "Balance",
        fallbackSymbol: "creditcard",
        tintHex: "#374151",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a StepFun API key from the macOS keychain and asks api.stepfun.com for your account balance. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a StepFun API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo StepFun API key",
                help: "Name of the macOS keychain generic-password item that holds your StepFun API key."
            ),
        ],
        windowsNote: "StepFun reports account balance facts, not a time window. The vendor does not state the currency.",
        isManuallyTracked: false
    )

    public static let resembleAI = ProviderDescriptor(
        kind: .resembleAI,
        displayName: "Resemble AI",
        vendor: "Resemble AI",
        summary: "Experimental. Wallet balances of a Resemble AI team account, in dollars.",
        windowSummary: "Balance",
        fallbackSymbol: "speaker.wave.2",
        tintHex: "#9A3412",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a Resemble AI API key from the macOS keychain and asks app.resemble.ai for your billing wallet. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a Resemble AI API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Resemble AI API key",
                help: "Name of the macOS keychain generic-password item that holds your Resemble AI API key."
            ),
        ],
        windowsNote: "Resemble AI reports wallet balance facts, not a time window.",
        isManuallyTracked: false
    )

    public static let vercelAIGateway = ProviderDescriptor(
        kind: .vercelAIGateway,
        displayName: "Vercel AI Gateway",
        vendor: "Vercel",
        summary: "Experimental. AI Gateway credits left and used for a Vercel team.",
        windowSummary: "Credits",
        fallbackSymbol: "triangle",
        tintHex: "#111111",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a Vercel AI Gateway API key from the macOS keychain and asks ai-gateway.vercel.sh for your credit balance. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a Vercel AI Gateway API key to the macOS keychain.",
        usagePageURL: URL(string: "https://vercel.com/dashboard"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Vercel AI Gateway API key",
                help: "Name of the macOS keychain generic-password item that holds your Vercel AI Gateway API key."
            ),
        ],
        windowsNote: "Vercel AI Gateway reports credit balance facts, not a time window.",
        isManuallyTracked: false
    )

    public static let zai = ProviderDescriptor(
        kind: .zai,
        displayName: "Z.AI GLM Coding Plan",
        vendor: "Z.AI",
        summary: "Experimental. Token usage of a personal GLM Coding Plan in the current five-hour window.",
        windowSummary: "5-hour",
        fallbackSymbol: "sparkles",
        tintHex: "#4F46E5",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a Z.AI API key from the macOS keychain and asks api.z.ai for your GLM Coding Plan quota. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a Z.AI API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Z.AI API key",
                help: "Name of the macOS keychain generic-password item that holds your Z.AI API key."
            ),
        ],
        windowsNote: "Z.AI reports token usage in the current five-hour window.",
        isManuallyTracked: false
    )

    public static let hyperbolic = ProviderDescriptor(
        kind: .hyperbolic,
        displayName: "Hyperbolic credit balance",
        vendor: "Hyperbolic",
        summary: "Experimental. Credit balance of a Hyperbolic account, in dollars.",
        windowSummary: "Balance",
        fallbackSymbol: "creditcard",
        tintHex: "#0EA5E9",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a Hyperbolic API key from the macOS keychain and asks api.hyperbolic.ai for your credit balance. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a Hyperbolic API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Hyperbolic API key",
                help: "Name of the macOS keychain generic-password item that holds your Hyperbolic API key."
            ),
        ],
        windowsNote: "Hyperbolic reports a credit balance fact, not a time window. The vendor states that one credit is one dollar.",
        isManuallyTracked: false
    )

    public static let xaiPrepaidBalance = ProviderDescriptor(
        kind: .xaiPrepaidBalance,
        displayName: "xAI prepaid credit",
        vendor: "xAI",
        summary: "Experimental. Prepaid API credit left on one xAI team, read with a management key.",
        windowSummary: "Balance",
        fallbackSymbol: "creditcard",
        tintHex: "#111111",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an xAI management API key from the macOS keychain and asks management-api.x.ai for the prepaid balance of the configured team. The key is used in memory only and is never stored or logged.",
        signInHint: "Add an xAI management API key to the macOS keychain and set the Team ID.",
        usagePageURL: URL(string: "https://console.x.ai/team/default/billing"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo xAI management API key",
                help: "Name of the macOS keychain generic-password item that holds your xAI management API key."
            ),
            ProviderSettingField(
                key: ProviderSettingKey.teamID,
                label: "Team ID",
                placeholder: "team-id",
                help: "The ID of the xAI team whose prepaid credit is read."
            ),
        ],
        windowsNote: "xAI reports prepaid credit left for a team, not a time window.",
        isManuallyTracked: false
    )

    public static let novita = ProviderDescriptor(
        kind: .novita,
        displayName: "Novita AI balance",
        vendor: "Novita AI",
        summary: "Experimental. Credit balance, top-up balance, credit limit and amount owed on a Novita AI account.",
        windowSummary: "Balance",
        fallbackSymbol: "creditcard",
        tintHex: "#4F46E5",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a Novita AI API key from the macOS keychain and asks api.novita.ai for your account balance. The key is used in memory only and is never stored or logged.",
        signInHint: "Add a Novita AI API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Novita AI API key",
                help: "Name of the macOS keychain generic-password item that holds your Novita AI API key."
            ),
        ],
        windowsNote: "Novita AI reports account balance facts, not a time window.",
        isManuallyTracked: false
    )

    public static let manual = ProviderDescriptor(
        kind: .manual,
        displayName: "Custom Agent",
        vendor: "Manual entry",
        summary: "Track any other agent by entering its windows yourself.",
        windowSummary: "You define the windows",
        fallbackSymbol: "slider.horizontal.3",
        tintHex: "#8E8E93",
        appBundleIdentifiers: [],
        dataSourceNote: "Nothing is read or sent. You enter the usage and Cupo keeps track of the reset schedule.",
        signInHint: "",
        usagePageURL: nil,
        settingsFields: [],
        windowsNote: "You choose how long each window lasts and when it resets. Cupo starts a fresh window at each reset.",
        isManuallyTracked: true
    )
}
