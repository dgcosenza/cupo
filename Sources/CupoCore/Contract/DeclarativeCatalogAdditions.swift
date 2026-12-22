import Foundation

/// Schema-1 providers added to the add-agent catalogue beyond the original nine.
/// Each descriptor is built from the matching file in `providers/definitions/`.
enum DeclarativeCatalogAdditions {
    static let anthropicCostReport = ProviderDescriptor(
        kind: .anthropicCostReport,
        displayName: "Anthropic API cost this month",
        vendor: "Anthropic",
        summary: "Experimental. What the organization's Claude API usage cost in the current UTC month, from the Admin API cost report.",
        windowSummary: "Balance",
        fallbackSymbol: "dollarsign.circle",
        tintHex: "#CC785C",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an Admin API key from the macOS keychain and asks api.anthropic.com for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an Admin API key to the macOS keychain.",
        usagePageURL: URL(string: "https://platform.claude.com/cost"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Anthropic Admin API key",
                help: "Name of the macOS keychain generic-password item that holds your Admin API key."
            )
        ],
        windowsNote: "Anthropic API cost this month reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "anthropic-cost-report"
    )

    static let cartesia = ProviderDescriptor(
        kind: .cartesia,
        displayName: "Cartesia",
        vendor: "Cartesia",
        summary: "Experimental. Credits consumed through the Cartesia API in the current UTC month, from the admin usage endpoint.",
        windowSummary: "Balance",
        fallbackSymbol: "waveform",
        tintHex: "#4C1D95",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an Admin API key from the macOS keychain and asks api.cartesia.ai for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an Admin API key to the macOS keychain.",
        usagePageURL: URL(string: "https://play.cartesia.ai/usage"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Cartesia Admin API key",
                help: "Name of the macOS keychain generic-password item that holds your Admin API key."
            )
        ],
        windowsNote: "Cartesia reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "cartesia"
    )

    static let deepgram = ProviderDescriptor(
        kind: .deepgram,
        displayName: "Deepgram",
        vendor: "Deepgram",
        summary: "Experimental. First outstanding balance of one Deepgram project.",
        windowSummary: "Balance",
        fallbackSymbol: "mic",
        tintHex: "#1F2937",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks api.deepgram.com for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain. Set Project ID.",
        usagePageURL: URL(string: "https://console.deepgram.com"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Deepgram API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            ),
            ProviderSettingField(
                key: "projectId",
                label: "Project ID",
                placeholder: "project_id of the project",
                help: "The project_id of the project whose balance is shown. GET https://api.deepgram.com/v1/projects with the same key lists each project_id."
            )
        ],
        windowsNote: "Deepgram reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "deepgram"
    )

    static let deeplFree = ProviderDescriptor(
        kind: .deeplFree,
        displayName: "DeepL API Free",
        vendor: "DeepL",
        summary: "Experimental. Characters translated in the current monthly usage period, against the character limit of the DeepL API Free plan.",
        windowSummary: "Monthly",
        fallbackSymbol: "translate",
        tintHex: "#1F3A5A",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an Authentication key from the macOS keychain and asks api-free.deepl.com for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an Authentication key to the macOS keychain.",
        usagePageURL: URL(string: "https://www.deepl.com/your-account/usage"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo DeepL Free API key",
                help: "Name of the macOS keychain generic-password item that holds your Authentication key."
            )
        ],
        windowsNote: "DeepL API Free reports Characters.",
        isManuallyTracked: false,
        definitionID: "deepl-free"
    )

    static let deeplPro = ProviderDescriptor(
        kind: .deeplPro,
        displayName: "DeepL API Pro",
        vendor: "DeepL",
        summary: "Experimental. Characters used in the current billing period of the DeepL API Pro plan; no limit is shown, because the API returns a placeholder when none is set.",
        windowSummary: "Balance",
        fallbackSymbol: "translate",
        tintHex: "#1F3A5A",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an Authentication key from the macOS keychain and asks api.deepl.com for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an Authentication key to the macOS keychain.",
        usagePageURL: URL(string: "https://www.deepl.com/your-account/usage"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo DeepL Pro API key",
                help: "Name of the macOS keychain generic-password item that holds your Authentication key."
            )
        ],
        windowsNote: "DeepL API Pro reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "deepl-pro"
    )

    static let deepseekAccount = ProviderDescriptor(
        kind: .deepseekAccount,
        displayName: "DeepSeek API balance",
        vendor: "DeepSeek",
        summary: "Experimental. Balance of the DeepSeek API account: total, topped up and granted (not expired).",
        windowSummary: "Balance",
        fallbackSymbol: "cpu",
        tintHex: "#2563EB",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks api.deepseek.com for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: URL(string: "https://platform.deepseek.com/"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo DeepSeek declarative API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "DeepSeek API balance reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "deepseek"
    )

    static let elevenLabs = ProviderDescriptor(
        kind: .elevenLabs,
        displayName: "ElevenLabs",
        vendor: "ElevenLabs",
        summary: "Experimental. Characters used against this subscription's character limit.",
        windowSummary: "Characters",
        fallbackSymbol: "waveform",
        tintHex: "#111827",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks api.elevenlabs.io for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo ElevenLabs API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "ElevenLabs reports Characters.",
        isManuallyTracked: false,
        definitionID: "elevenlabs"
    )

    static let featherlessCredits = ProviderDescriptor(
        kind: .featherlessCredits,
        displayName: "Featherless AI credits",
        vendor: "Featherless AI",
        summary: "Experimental. Credit balance of a Featherless AI account, and the part reserved for requests in flight.",
        windowSummary: "Balance",
        fallbackSymbol: "creditcard",
        tintHex: "#7C3AED",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an Admin API key from the macOS keychain and asks api.featherless.ai for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an Admin API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Featherless Admin API key",
                help: "Name of the macOS keychain generic-password item that holds your Admin API key."
            )
        ],
        windowsNote: "Featherless AI credits reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "featherless-credits"
    )

    static let linkup = ProviderDescriptor(
        kind: .linkup,
        displayName: "Linkup",
        vendor: "Linkup",
        summary: "Experimental. Prepaid balance left on the account.",
        windowSummary: "Balance",
        fallbackSymbol: "link",
        tintHex: "#3730A3",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks api.linkup.so for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: URL(string: "https://app.linkup.so/organization/billing"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Linkup API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "Linkup reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "linkup"
    )

    static let mistralSpendLimit = ProviderDescriptor(
        kind: .mistralSpendLimit,
        displayName: "Mistral AI monthly spending limit",
        vendor: "Mistral AI",
        summary: "Experimental. Monthly spending limit of a Mistral AI organization and the usage counted against it, read with an Admin API key.",
        windowSummary: "Monthly",
        fallbackSymbol: "gauge",
        tintHex: "#FA520F",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an Admin API key from the macOS keychain and asks api.mistral.ai for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an Admin API key to the macOS keychain.",
        usagePageURL: URL(string: "https://admin.mistral.ai/organization/billing"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Mistral Admin API key",
                help: "Name of the macOS keychain generic-password item that holds your Admin API key."
            )
        ],
        windowsNote: "Mistral AI monthly spending limit reports Monthly spending limit.",
        isManuallyTracked: false,
        definitionID: "mistral-spend-limit"
    )

    static let moonshotCN = ProviderDescriptor(
        kind: .moonshotCN,
        displayName: "Moonshot (Kimi API, China platform)",
        vendor: "Moonshot AI",
        summary: "Experimental. Available, voucher and cash balance on the China platform of the Kimi API (platform.kimi.com keys).",
        windowSummary: "Balance",
        fallbackSymbol: "moon",
        tintHex: "#0F172A",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks api.moonshot.cn for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: URL(string: "https://platform.kimi.com/"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Moonshot China API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "Moonshot (Kimi API, China platform) reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "moonshot-cn"
    )

    static let moonshotInternational = ProviderDescriptor(
        kind: .moonshotInternational,
        displayName: "Moonshot (Kimi API, international)",
        vendor: "Moonshot AI",
        summary: "Experimental. Available, voucher and cash balance on the international Kimi API platform (platform.kimi.ai keys).",
        windowSummary: "Balance",
        fallbackSymbol: "moon",
        tintHex: "#0F172A",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks api.moonshot.ai for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: URL(string: "https://platform.kimi.ai/"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Moonshot international API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "Moonshot (Kimi API, international) reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "moonshot"
    )

    static let openRouterCredits = ProviderDescriptor(
        kind: .openRouterCredits,
        displayName: "OpenRouter credits",
        vendor: "OpenRouter",
        summary: "Experimental. Credits bought and used on the OpenRouter account. Needs a management key.",
        windowSummary: "Credits",
        fallbackSymbol: "dollarsign.circle",
        tintHex: "#6366F1",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads a Management API key from the macOS keychain and asks openrouter.ai for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add a Management API key to the macOS keychain.",
        usagePageURL: URL(string: "https://openrouter.ai/settings/credits"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo OpenRouter management API key",
                help: "Name of the macOS keychain generic-password item that holds your Management API key."
            )
        ],
        windowsNote: "OpenRouter credits reports Credits.",
        isManuallyTracked: false,
        definitionID: "openrouter-credits"
    )

    static let openRouterKey = ProviderDescriptor(
        kind: .openRouterKey,
        displayName: "OpenRouter key",
        vendor: "OpenRouter",
        summary: "Experimental. Spending limit and usage of this one OpenRouter API key.",
        windowSummary: "Key limit",
        fallbackSymbol: "key",
        tintHex: "#6366F1",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks openrouter.ai for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: URL(string: "https://openrouter.ai/settings/credits"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo OpenRouter key-limit API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "OpenRouter key reports Key limit.",
        isManuallyTracked: false,
        definitionID: "openrouter"
    )

    static let poe = ProviderDescriptor(
        kind: .poe,
        displayName: "Poe",
        vendor: "Quora",
        summary: "Experimental. Points you can spend right now, plan and add-on points together.",
        windowSummary: "Balance",
        fallbackSymbol: "bubble.left.and.bubble.right",
        tintHex: "#5B21B6",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks api.poe.com for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Poe API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "Poe reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "poe"
    )

    static let requesty = ProviderDescriptor(
        kind: .requesty,
        displayName: "Requesty",
        vendor: "Requesty",
        summary: "Experimental. Prepaid USD balance of the organization, read with an admin key.",
        windowSummary: "Balance",
        fallbackSymbol: "arrow.triangle.branch",
        tintHex: "#4F46E5",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an Admin API key from the macOS keychain and asks api-v2.requesty.ai for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an Admin API key to the macOS keychain.",
        usagePageURL: URL(string: "https://app.requesty.ai/settings/billing"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Requesty Admin API key",
                help: "Name of the macOS keychain generic-password item that holds your Admin API key."
            )
        ],
        windowsNote: "Requesty reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "requesty"
    )

    static let revAI = ProviderDescriptor(
        kind: .revAI,
        displayName: "Rev AI",
        vendor: "Rev AI",
        summary: "Experimental. Free, purchased and total balances of the developer account, in US dollars.",
        windowSummary: "Balance",
        fallbackSymbol: "mic",
        tintHex: "#0B5563",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an Access token from the macOS keychain and asks api.rev.ai for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an Access token to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Rev AI access token",
                help: "Name of the macOS keychain generic-password item that holds your Access token."
            )
        ],
        windowsNote: "Rev AI reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "rev-ai"
    )

    static let siliconFlowAccount = ProviderDescriptor(
        kind: .siliconFlowAccount,
        displayName: "SiliconFlow API balance",
        vendor: "SiliconFlow",
        summary: "Experimental. Account balance on SiliconFlow (api.siliconflow.com). The vendor does not state the currency.",
        windowSummary: "Balance",
        fallbackSymbol: "cube",
        tintHex: "#7C3AED",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks api.siliconflow.com for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: URL(string: "https://cloud.siliconflow.com/"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo SiliconFlow declarative API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "SiliconFlow API balance reports labelled facts, not a time window.",
        isManuallyTracked: false,
        definitionID: "siliconflow"
    )

    static let tavily = ProviderDescriptor(
        kind: .tavily,
        displayName: "Tavily",
        vendor: "Tavily",
        summary: "Experimental. API credits used this billing period, for the plan and for this key.",
        windowSummary: "Monthly",
        fallbackSymbol: "magnifyingglass",
        tintHex: "#0F766E",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks api.tavily.com for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: URL(string: "https://app.tavily.com"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Tavily API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "Tavily reports Plan credits, This API key.",
        isManuallyTracked: false,
        definitionID: "tavily"
    )

    static let venice = ProviderDescriptor(
        kind: .venice,
        displayName: "Venice AI",
        vendor: "Venice AI",
        summary: "Experimental. DIEM left in the current epoch, which refreshes at 00:00 UTC, and the USD balance of the account.",
        windowSummary: "Daily",
        fallbackSymbol: "sparkles",
        tintHex: "#1D4ED8",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an Admin API key from the macOS keychain and asks api.venice.ai for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an Admin API key to the macOS keychain.",
        usagePageURL: URL(string: "https://venice.ai/settings/api"),
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Venice Admin API key",
                help: "Name of the macOS keychain generic-password item that holds your Admin API key."
            )
        ],
        windowsNote: "Venice AI reports DIEM this epoch.",
        isManuallyTracked: false,
        definitionID: "venice"
    )

    static let zhipuBigModel = ProviderDescriptor(
        kind: .zhipuBigModel,
        displayName: "Zhipu BigModel Coding Plan",
        vendor: "Zhipu AI",
        summary: "Experimental. Token usage of a personal GLM Coding Plan in the current five-hour window, on the BigModel platform.",
        windowSummary: "5-hour",
        fallbackSymbol: "brain",
        tintHex: "#0F766E",
        appBundleIdentifiers: [],
        dataSourceNote: "Experimental. Reads an API key from the macOS keychain and asks open.bigmodel.cn for this reading. The key is used in memory only and is never stored or logged. Nothing else is read or sent.",
        signInHint: "Add an API key to the macOS keychain.",
        usagePageURL: nil,
        settingsFields: [
            ProviderSettingField(
                key: ProviderSettingKey.keychainService,
                label: "Keychain service",
                placeholder: "Cupo Zhipu API key",
                help: "Name of the macOS keychain generic-password item that holds your API key."
            )
        ],
        windowsNote: "Zhipu BigModel Coding Plan reports 5-hour token usage.",
        isManuallyTracked: false,
        definitionID: "zhipu-bigmodel"
    )

    static let descriptors: [ProviderDescriptor] = [
        anthropicCostReport,
        cartesia,
        deepgram,
        deeplFree,
        deeplPro,
        deepseekAccount,
        elevenLabs,
        featherlessCredits,
        linkup,
        mistralSpendLimit,
        moonshotCN,
        moonshotInternational,
        openRouterCredits,
        openRouterKey,
        poe,
        requesty,
        revAI,
        siliconFlowAccount,
        tavily,
        venice,
        zhipuBigModel,
    ]
}
