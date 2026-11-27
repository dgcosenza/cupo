import Foundation
import CupoCore

public extension DeclarativeProvider {
    /// All declarative providers shipped in this build, in catalog order.
    static let shippedSpecs: [ShippedSpec] = [
        synthetic,
        deepInfra,
        stepFun,
        resembleAI,
        vercelAIGateway,
        zai,
        hyperbolic,
        xaiPrepaidBalance,
        novita,
    ]

    static let synthetic = ShippedSpec(
        kind: .synthetic,
        definitionID: "synthetic",
        defaultKeychainService: "Cupo Synthetic API key",
        definitionData: Data(#"""
{
  "schema": 1,
  "id": "synthetic",
  "displayName": "Synthetic",
  "vendor": "Synthetic",
  "summary": "Subscription quota as the quotas endpoint reports it, and the renewal time it reports.",
  "status": "experimental",
  "documentation": "https://dev.synthetic.new/docs/synthetic/quotas",
  "fallbackSymbol": "square.stack.3d.up",
  "tintHex": "#374151",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "SYNTHETIC_API_KEY"
      ]
    },
    "settings": []
  },
  "requests": [
    {
      "id": "quotas",
      "method": "GET",
      "url": "https://api.synthetic.new/v2/quotas",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [
    {
      "id": "subscription",
      "title": "Subscription quota",
      "used": {
        "path": "subscription.requests"
      },
      "limit": {
        "path": "subscription.limit"
      },
      "note": "{{remaining}} of {{limit}} left"
    }
  ],
  "facts": [
    {
      "label": "Renewal time (as reported)",
      "value": {
        "path": "subscription.renewsAt"
      },
      "style": "text"
    }
  ]
}
"""#.utf8)
    )

    static let deepInfra = ShippedSpec(
        kind: .deepInfra,
        definitionID: "deepinfra",
        defaultKeychainService: "Cupo DeepInfra API key",
        definitionData: Data(#"""
{
  "schema": 1,
  "id": "deepinfra",
  "displayName": "DeepInfra balance",
  "vendor": "DeepInfra",
  "summary": "Funds ready to spend and usage since the last invoice on a DeepInfra account. The vendor states no currency.",
  "status": "experimental",
  "documentation": "https://docs.deepinfra.com/api-reference/billing/get-checklist.md",
  "fallbackSymbol": "creditcard",
  "tintHex": "#0F6FFF",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": ["DEEPINFRA_API_KEY"],
      "help": "A full-access API key, created in the DeepInfra dashboard."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "checklist",
      "method": "GET",
      "url": "https://api.deepinfra.com/payment/checklist",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Ready to spend (no unit given)",
      "value": { "path": "stripe_balance", "negate": true },
      "style": "number"
    },
    {
      "label": "Usage since last invoice (no unit given)",
      "value": { "path": "recent" },
      "style": "number"
    }
  ]
}
"""#.utf8)
    )

    static let stepFun = ShippedSpec(
        kind: .stepFun,
        definitionID: "stepfun",
        defaultKeychainService: "Cupo StepFun API key",
        definitionData: Data(#"""
{
  "schema": 1,
  "id": "stepfun",
  "displayName": "StepFun",
  "vendor": "StepFun",
  "summary": "Available balance of the StepFun account. The vendor does not state the currency.",
  "status": "experimental",
  "documentation": "https://platform.stepfun.com/docs/api-reference/accounts/get",
  "fallbackSymbol": "creditcard",
  "tintHex": "#374151",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": []
    },
    "settings": []
  },
  "requests": [
    {
      "id": "account",
      "method": "GET",
      "url": "https://api.stepfun.com/v1/accounts",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Available balance",
      "value": {
        "path": "balance"
      },
      "style": "number"
    },
    {
      "label": "Total top-ups",
      "value": {
        "path": "total_cash_balance"
      },
      "style": "number"
    },
    {
      "label": "Total gifts",
      "value": {
        "path": "total_voucher_balance"
      },
      "style": "number"
    },
    {
      "label": "Account type",
      "value": {
        "path": "type"
      },
      "style": "capitalized"
    }
  ]
}
"""#.utf8)
    )

    static let resembleAI = ShippedSpec(
        kind: .resembleAI,
        definitionID: "resemble-ai",
        defaultKeychainService: "Cupo Resemble AI API key",
        definitionData: Data(#"""
{
  "schema": 1,
  "id": "resemble-ai",
  "displayName": "Resemble AI",
  "vendor": "Resemble AI",
  "summary": "Wallet balances of the team account, in dollars, and the low-balance flag of the wallet.",
  "status": "experimental",
  "documentation": "https://docs.resemble.ai/api-reference/billing-wallet/get-billing-wallet",
  "fallbackSymbol": "speaker.wave.2",
  "tintHex": "#9A3412",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "RESEMBLE_API_KEY"
      ],
      "help": "API key from the API page of your Resemble account (app.resemble.ai/hub/api); its owner must be able to manage billing."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "wallet",
      "method": "GET",
      "url": "https://app.resemble.ai/billing/api/v1/wallet",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Total balance (dollars)",
      "value": {
        "path": "wallet.balance_dollars"
      },
      "style": "number"
    },
    {
      "label": "Cash balance (dollars)",
      "value": {
        "path": "wallet.cash_balance_dollars"
      },
      "style": "number"
    },
    {
      "label": "Promotional balance (dollars)",
      "value": {
        "path": "wallet.promotional_balance_dollars"
      },
      "style": "number"
    },
    {
      "label": "Lifetime consumed (dollars)",
      "value": {
        "path": "wallet.lifetime_consumed_dollars"
      },
      "style": "number"
    },
    {
      "label": "Low balance",
      "value": {
        "path": "wallet.low_balance"
      },
      "style": "yesNo"
    }
  ]
}
"""#.utf8)
    )

    static let vercelAIGateway = ShippedSpec(
        kind: .vercelAIGateway,
        definitionID: "vercel-ai-gateway",
        defaultKeychainService: "Cupo Vercel AI Gateway API key",
        definitionData: Data(#"""
{
  "schema": 1,
  "id": "vercel-ai-gateway",
  "displayName": "Vercel AI Gateway",
  "vendor": "Vercel",
  "summary": "AI Gateway Credits left on the team, and the credits used to date.",
  "status": "experimental",
  "documentation": "https://vercel.com/docs/ai-gateway/sdks-and-apis/rest-api",
  "fallbackSymbol": "triangle",
  "tintHex": "#111111",
  "usagePageURL": "https://vercel.com/dashboard",
  "credentials": {
    "secret": {
      "label": "AI Gateway API key",
      "env": [
        "AI_GATEWAY_API_KEY"
      ],
      "help": "The team is inferred from this AI Gateway API key."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "credits",
      "method": "GET",
      "url": "https://ai-gateway.vercel.sh/v1/credits",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Credits left",
      "value": {
        "path": "balance"
      },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Credits used to date",
      "value": {
        "path": "total_used"
      },
      "style": "currency",
      "currency": "USD"
    }
  ]
}
"""#.utf8)
    )

    static let zai = ShippedSpec(
        kind: .zai,
        definitionID: "zai",
        defaultKeychainService: "Cupo Z.AI API key",
        definitionData: Data(#"""
{
  "schema": 1,
  "id": "zai",
  "displayName": "Z.AI GLM Coding Plan",
  "vendor": "Z.AI",
  "summary": "Token usage of a personal GLM Coding Plan in the current five-hour window.",
  "status": "experimental",
  "documentation": "https://github.com/zai-org/zai-coding-plugins/blob/main/plugins/glm-plan-usage/skills/usage-query-skill/scripts/query-usage.mjs",
  "fallbackSymbol": "sparkles",
  "tintHex": "#4F46E5",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [],
      "help": "Create it under Individual Coding Plan > Plan Overview at https://z.ai/manage-apikey/apikey-list; a Team Plan member uses the key from Team Coding Plan > My Plan."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "quotaLimit",
      "method": "GET",
      "url": "https://api.z.ai/api/monitor/usage/quota/limit",
      "headers": {
        "Authorization": "{{secret}}",
        "Accept-Language": "en-US,en",
        "Content-Type": "application/json"
      }
    }
  ],
  "windows": [
    {
      "id": "fiveHour",
      "title": "5-hour token usage",
      "kind": "fiveHour",
      "percentUsed": {
        "path": "data.limits[type=TOKENS_LIMIT].percentage"
      },
      "note": "Token usage in the current five-hour window."
    }
  ],
  "facts": []
}
"""#.utf8)
    )

    static let hyperbolic = ShippedSpec(
        kind: .hyperbolic,
        definitionID: "hyperbolic",
        defaultKeychainService: "Cupo Hyperbolic API key",
        definitionData: Data(#"""
{
  "schema": 1,
  "id": "hyperbolic",
  "displayName": "Hyperbolic credit balance",
  "vendor": "Hyperbolic",
  "summary": "Credit balance of a Hyperbolic account, in dollars: the vendor states that one credit is one dollar.",
  "status": "experimental",
  "documentation": "https://hyperbolic.ai/docs/api-reference/balances/get-the-current-user-or-organization-accounts-balance.md",
  "fallbackSymbol": "creditcard",
  "tintHex": "#0EA5E9",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": ["HYPERBOLIC_API_KEY"],
      "help": "A Bearer API key of the Hyperbolic account whose balance is read."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "balance",
      "method": "GET",
      "url": "https://api.hyperbolic.ai/v2/customer/balance",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Credit balance",
      "value": { "path": "balanceCents", "scale": 0.01 },
      "style": "currency",
      "currency": "USD"
    }
  ]
}
"""#.utf8)
    )

    static let xaiPrepaidBalance = ShippedSpec(
        kind: .xaiPrepaidBalance,
        definitionID: "xai-prepaid-balance",
        defaultKeychainService: "Cupo xAI management API key",
        definitionData: Data(#"""
{
  "schema": 1,
  "id": "xai-prepaid-balance",
  "displayName": "xAI prepaid credit",
  "vendor": "xAI",
  "summary": "Prepaid API credit left on one xAI team, read with a management key.",
  "status": "experimental",
  "documentation": "https://docs.x.ai/developers/rest-api-reference/management/billing",
  "fallbackSymbol": "creditcard",
  "tintHex": "#111111",
  "usagePageURL": "https://console.x.ai/team/default/billing",
  "credentials": {
    "secret": {
      "label": "Management API key",
      "env": ["XAI_MANAGEMENT_API_KEY"],
      "help": "A management key from the xAI console (Settings, Management Keys); it is a different credential from a regular API key."
    },
    "settings": [
      {
        "key": "teamId",
        "label": "Team ID",
        "placeholder": "team-id",
        "help": "The ID of the team whose prepaid credit is read; the management API takes it in the path.",
        "required": true
      }
    ]
  },
  "requests": [
    {
      "id": "prepaidBalance",
      "method": "GET",
      "url": "https://management-api.x.ai/v1/billing/teams/{{setting:teamId}}/prepaid/balance",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Prepaid credit left",
      "value": { "path": "total.val", "scale": 0.01, "negate": true },
      "style": "currency",
      "currency": "USD"
    }
  ]
}
"""#.utf8)
    )

    static let novita = ShippedSpec(
        kind: .novita,
        definitionID: "novita",
        defaultKeychainService: "Cupo Novita AI API key",
        definitionData: Data(#"""
{
  "schema": 1,
  "id": "novita",
  "displayName": "Novita AI balance",
  "vendor": "Novita AI",
  "summary": "Credit balance, top-up balance, credit limit and amount owed of a Novita AI account, in US dollars.",
  "status": "experimental",
  "documentation": "https://docs.novita.ai/api-reference/basic-get-user-balance.md",
  "fallbackSymbol": "creditcard",
  "tintHex": "#4F46E5",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": ["NOVITA_API_KEY"],
      "help": "An API key of the Novita AI account whose balance is read."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "balance",
      "method": "GET",
      "url": "https://api.novita.ai/openapi/v1/billing/balance/detail",
      "headers": {
        "Authorization": "Bearer {{secret}}",
        "Content-Type": "application/json"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Credit balance",
      "value": { "path": "availableBalance", "scale": 0.0001 },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Top-up balance",
      "value": { "path": "cashBalance", "scale": 0.0001 },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Credit limit",
      "value": { "path": "creditLimit", "scale": 0.0001 },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Amount owed",
      "value": { "path": "outstandingInvoices", "scale": 0.0001 },
      "style": "currency",
      "currency": "USD"
    }
  ]
}
"""#.utf8)
    )

    /// Creates every shipped declarative provider. Throws if an embedded definition is invalid.
    static func shippedProviders() throws -> [DeclarativeProvider] {
        try shippedSpecs.map { try DeclarativeProvider(spec: $0) }
    }

    /// Creates every shipped declarative provider, skipping any embedded definition that cannot be parsed.
    /// Embedded definitions are validated by tests, so skipping should never happen in a correct build.
    static func shippedProvidersSafe() -> [DeclarativeProvider] {
        shippedSpecs.compactMap { try? DeclarativeProvider(spec: $0) }
    }
}
