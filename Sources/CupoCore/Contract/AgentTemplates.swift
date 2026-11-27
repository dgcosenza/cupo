import Foundation

/// One usage window of an `AgentTemplate`: what the hand-maintained window is called and how often it resets.
public struct TemplateWindow: Sendable, Hashable {
    /// Short English title, e.g. "Premium requests".
    public let title: String
    public let kind: WindowKind
    /// Window length in seconds. For a window that follows the calendar month this is the nominal 30 days.
    public let periodSeconds: TimeInterval
    /// `true` when the window resets on the same day every calendar month (see `ManualWindow.followsCalendarMonth`).
    public let followsCalendarMonth: Bool

    public init(title: String, kind: WindowKind, periodSeconds: TimeInterval, followsCalendarMonth: Bool = false) {
        self.title = title
        self.kind = kind
        self.periodSeconds = periodSeconds
        self.followsCalendarMonth = followsCalendarMonth
    }

    /// A window that resets on the same day every calendar month.
    public static func monthly(_ title: String) -> TemplateWindow {
        TemplateWindow(title: title, kind: .monthly, periodSeconds: 30 * 86_400, followsCalendarMonth: true)
    }

    /// A window that resets every 24 hours.
    public static func daily(_ title: String) -> TemplateWindow {
        TemplateWindow(title: title, kind: .daily, periodSeconds: 86_400)
    }

    /// A window that resets every 7 days.
    public static func weekly(_ title: String) -> TemplateWindow {
        TemplateWindow(title: title, kind: .weekly, periodSeconds: 7 * 86_400)
    }

    /// A window of any other length, in hours.
    public static func hours(_ hours: Double, _ title: String) -> TemplateWindow {
        TemplateWindow(title: title, kind: .custom, periodSeconds: hours * 3_600)
    }
}

/// A well-known AI tool that Cupo cannot read automatically but can recognize on this Mac and track by hand.
///
/// A template is data only. An account made from one is an ordinary hand-maintained account
/// (`ProviderKind.manual`) that remembers the template in its `templateID` setting. Its windows start as the
/// template says and the user can change every one of them, because plans differ.
public struct AgentTemplate: Sendable, Hashable, Identifiable {
    /// Stable identifier, e.g. `github-copilot`. Stored in settings and in accounts: never rename one.
    public let id: String
    public let displayName: String
    public let vendor: String
    /// One line for the gallery and the discovery sheet.
    public let summary: String
    /// SF Symbol used when the tool’s own application icon is not available.
    public let fallbackSymbol: String
    /// Tint as `#RRGGBB`, used with the fallback symbol.
    public let tintHex: String
    /// Application bundles that reveal the tool, by file name ("Cursor.app"). Looked up in `/Applications` and
    /// `~/Applications`.
    public let appNames: [String]
    /// Bundle identifiers of the tool’s applications, used to borrow the icon.
    public let appBundleIdentifiers: [String]
    /// Command-line tools that reveal it, by name. Looked up on Cupo’s tool search path.
    public let commands: [String]
    /// Files or folders that reveal it, relative to the home folder.
    public let homePaths: [String]
    /// The windows a new account starts with.
    public let windows: [TemplateWindow]
    /// What the user should check: plans differ, and Cupo cannot read this tool’s numbers.
    public let planNote: String
    /// Where the vendor shows the usage, when there is a stable page for it.
    public let usagePageURL: URL?

    public init(
        id: String, displayName: String, vendor: String, summary: String,
        fallbackSymbol: String, tintHex: String,
        appNames: [String] = [], appBundleIdentifiers: [String] = [],
        commands: [String] = [], homePaths: [String] = [],
        windows: [TemplateWindow], planNote: String, usagePageURL: URL? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.vendor = vendor
        self.summary = summary
        self.fallbackSymbol = fallbackSymbol
        self.tintHex = tintHex
        self.appNames = appNames
        self.appBundleIdentifiers = appBundleIdentifiers
        self.commands = commands
        self.homePaths = homePaths
        self.windows = windows
        self.planNote = planNote
        self.usagePageURL = usagePageURL
    }
}

/// The AI tools Cupo recognizes and tracks by hand, in the order the gallery shows them.
///
/// Only tools whose plans have usage windows are listed. A tool that bills per request with the user’s own
/// API key, or that runs models locally, has no window to track; "Custom Agent" covers anything else.
public enum AgentTemplateCatalog {
    public static let all: [AgentTemplate] = [
        cursor, windsurf, chatGPT, qwenCode, kimi, perplexity, kiro, augment, factoryDroid,
        groq, mistral,
    ]

    /// The template with this identifier, or `nil` when the catalog has none (an account can outlive its template).
    public static func template(id: String) -> AgentTemplate? {
        all.first { $0.id == id }
    }

    public static let cursor = AgentTemplate(
        id: "cursor",
        displayName: "Cursor",
        vendor: "Anysphere",
        summary: "Included usage per billing month, tracked by hand.",
        fallbackSymbol: "cursorarrow.rays",
        tintHex: "#6B7280",
        appNames: ["Cursor.app"],
        appBundleIdentifiers: ["com.todesktop.230313mzl4w4u92"],
        commands: ["cursor-agent"],
        homePaths: [".cursor"],
        windows: [.monthly("Included usage")],
        planNote: "Cursor’s included usage renews on your billing date. Set the reset date to that day; the dashboard shows it.",
        usagePageURL: URL(string: "https://cursor.com/dashboard")
    )

    public static let windsurf = AgentTemplate(
        id: "windsurf",
        displayName: "Windsurf",
        vendor: "Windsurf",
        summary: "Prompt credits per billing month, tracked by hand.",
        fallbackSymbol: "wind",
        tintHex: "#0EA5A4",
        appNames: ["Windsurf.app"],
        appBundleIdentifiers: ["com.exafunction.windsurf"],
        homePaths: [".codeium/windsurf"],
        windows: [.monthly("Prompt credits")],
        planNote: "Windsurf’s prompt credits renew on your billing date. Set the reset date to that day."
    )

    public static let chatGPT = AgentTemplate(
        id: "chatgpt",
        displayName: "ChatGPT",
        vendor: "OpenAI",
        summary: "Chat message limits, tracked by hand. Codex is read automatically as its own agent.",
        fallbackSymbol: "bubble.left.and.text.bubble.right",
        tintHex: "#10A37F",
        appNames: ["ChatGPT.app"],
        appBundleIdentifiers: ["com.openai.chat", "com.openai.codex"],
        windows: [.hours(3, "3-hour window"), .weekly("Weekly")],
        planNote: "ChatGPT counts messages per model over a rolling window of a few hours, and some models per week. Keep the windows that apply to your plan and remove the others."
    )

    public static let qwenCode = AgentTemplate(
        id: "qwen-code",
        displayName: "Qwen Code",
        vendor: "Alibaba Cloud",
        summary: "Requests per day, tracked by hand.",
        fallbackSymbol: "terminal",
        tintHex: "#615CED",
        commands: ["qwen"],
        homePaths: [".qwen"],
        windows: [.daily("Daily requests")],
        planNote: "Qwen Code counts requests per day. Set the reset time to the one your account shows."
    )

    public static let kimi = AgentTemplate(
        id: "kimi",
        displayName: "Kimi",
        vendor: "Moonshot AI",
        summary: "Chat and API usage, tracked by hand.",
        fallbackSymbol: "moon",
        tintHex: "#0F172A",
        appNames: ["Kimi.app", "Moonshot.app"],
        appBundleIdentifiers: ["ai.moonshot.kimi", "com.moonshot.kimi"],
        commands: ["kimi"],
        homePaths: [".kimi"],
        windows: [.daily("Daily requests")],
        planNote: "Kimi plans differ and may include API and personal chat limits. Set the windows that apply to your plan.",
        usagePageURL: URL(string: "https://platform.kimi.ai/")
    )

    public static let perplexity = AgentTemplate(
        id: "perplexity",
        displayName: "Perplexity",
        vendor: "Perplexity",
        summary: "Pro searches per day, tracked by hand.",
        fallbackSymbol: "magnifyingglass",
        tintHex: "#20808D",
        appNames: ["Perplexity.app"],
        appBundleIdentifiers: ["ai.perplexity.mac"],
        windows: [.daily("Pro searches")],
        planNote: "Perplexity counts Pro searches per day. Set the reset time to the one your account shows."
    )

    public static let kiro = AgentTemplate(
        id: "kiro",
        displayName: "Kiro",
        vendor: "Amazon Web Services",
        summary: "Credits per billing month, tracked by hand.",
        fallbackSymbol: "sparkle",
        tintHex: "#7C3AED",
        appNames: ["Kiro.app"],
        appBundleIdentifiers: ["dev.kiro.desktop"],
        commands: ["kiro-cli"],
        homePaths: [".kiro"],
        windows: [.monthly("Credits")],
        planNote: "Kiro’s credits renew on your billing date. Set the reset date to that day."
    )

    public static let augment = AgentTemplate(
        id: "augment",
        displayName: "Augment Code",
        vendor: "Augment",
        summary: "Credits per billing month, tracked by hand.",
        fallbackSymbol: "plus.forwardslash.minus",
        tintHex: "#16A34A",
        commands: ["auggie"],
        homePaths: [".augment"],
        windows: [.monthly("Credits")],
        planNote: "Augment’s credits renew on your billing date. Set the reset date to that day."
    )

    public static let factoryDroid = AgentTemplate(
        id: "factory-droid",
        displayName: "Factory Droid",
        vendor: "Factory",
        summary: "Tokens per billing month, tracked by hand.",
        fallbackSymbol: "gearshape.2",
        tintHex: "#F97316",
        commands: ["droid"],
        homePaths: [".factory"],
        windows: [.monthly("Standard tokens")],
        planNote: "Factory’s included tokens renew on your billing date. Set the reset date to that day."
    )

    public static let groq = AgentTemplate(
        id: "groq",
        displayName: "Groq",
        vendor: "Groq",
        summary: "Daily usage, tracked by hand. Groq has no public balance API.",
        fallbackSymbol: "bolt.fill",
        tintHex: "#F55036",
        windows: [.daily("Daily usage")],
        planNote: "Groq has no public balance API, so this agent is tracked by hand. Set the window to match the limit your Groq plan shows.",
        usagePageURL: URL(string: "https://console.groq.com/settings/limits")
    )

    public static let mistral = AgentTemplate(
        id: "mistral",
        displayName: "Mistral",
        vendor: "Mistral AI",
        summary: "Monthly usage, tracked by hand.",
        fallbackSymbol: "wind",
        tintHex: "#FF7000",
        windows: [.monthly("Monthly usage")],
        planNote: "Mistral has no public balance API, so this agent is tracked by hand. Set the reset date and window to match your plan.",
        usagePageURL: URL(string: "https://console.mistral.ai/")
    )
}
