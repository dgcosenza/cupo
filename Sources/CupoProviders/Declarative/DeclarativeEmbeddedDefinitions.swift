import Foundation
import CupoCore

/// Checked-in schema-1 definitions, embedded so the app binary does not read the source tree.
/// Regenerated from `providers/definitions/*.json`. The bytes are the files.
enum DeclarativeEmbeddedDefinitions {
    typealias ShippedSpec = DeclarativeProvider.ShippedSpec

    static let data: [String: Data] = [
        "synthetic": Data(##"""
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

"""##.utf8),
        "deepinfra": Data(##"""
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

"""##.utf8),
        "stepfun": Data(##"""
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

"""##.utf8),
        "resemble-ai": Data(##"""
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

"""##.utf8),
        "vercel-ai-gateway": Data(##"""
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

"""##.utf8),
        "zai": Data(##"""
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

"""##.utf8),
        "hyperbolic": Data(##"""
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

"""##.utf8),
        "xai-prepaid-balance": Data(##"""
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

"""##.utf8),
        "novita": Data(##"""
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

"""##.utf8),
        "anthropic-cost-report": Data(##"""
{
  "schema": 1,
  "id": "anthropic-cost-report",
  "displayName": "Anthropic API cost this month",
  "vendor": "Anthropic",
  "summary": "What the organization's Claude API usage cost in the current UTC month, from the Admin API cost report.",
  "status": "experimental",
  "documentation": "https://platform.claude.com/docs/en/api/beta/organization/cost_report/retrieve",
  "fallbackSymbol": "dollarsign.circle",
  "tintHex": "#CC785C",
  "usagePageURL": "https://platform.claude.com/cost",
  "credentials": {
    "secret": {
      "label": "Admin API key",
      "env": ["ANTHROPIC_ADMIN_KEY"],
      "help": "An Admin API key (sk-ant-admin01-...) from the Claude Console; a workspace API key does not work."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "costReport",
      "method": "GET",
      "url": "https://api.anthropic.com/v1/organizations/cost_report?starting_at={{time:startOfMonthUTC:rfc3339}}&bucket_width=1d&limit=31",
      "headers": {
        "x-api-key": "{{secret}}",
        "anthropic-version": "2023-06-01"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Cost this month (UTC)",
      "value": { "path": "data[*].results[0].amount", "scale": 0.01, "aggregate": "sum" },
      "style": "currency",
      "currency": "USD"
    }
  ]
}

"""##.utf8),
        "cartesia": Data(##"""
{
  "schema": 1,
  "id": "cartesia",
  "displayName": "Cartesia",
  "vendor": "Cartesia",
  "summary": "Credits consumed through the Cartesia API in the current UTC month, from the admin usage endpoint.",
  "status": "experimental",
  "documentation": "https://docs.cartesia.ai/api-reference/usage/credits",
  "fallbackSymbol": "waveform",
  "tintHex": "#4C1D95",
  "usagePageURL": "https://play.cartesia.ai/usage",
  "credentials": {
    "secret": {
      "label": "Admin API key",
      "env": [
        "CARTESIA_ADMIN_API_KEY"
      ],
      "help": "Cartesia admin API key, which starts with sk_car_admin_; the usage endpoint's only documented security scheme is the admin key."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "credits",
      "method": "GET",
      "url": "https://api.cartesia.ai/usage/credits?start_ts={{time:startOfMonthUTC:rfc3339}}&end_ts={{time:now:rfc3339}}",
      "headers": {
        "Authorization": "Bearer {{secret}}",
        "Cartesia-Version": "2026-08-14"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Credits used this month",
      "value": {
        "path": "data[*].credits",
        "aggregate": "sum"
      },
      "style": "number"
    }
  ]
}

"""##.utf8),
        "deepgram": Data(##"""
{
  "schema": 1,
  "id": "deepgram",
  "displayName": "Deepgram",
  "vendor": "Deepgram",
  "summary": "First outstanding balance of one Deepgram project.",
  "status": "experimental",
  "documentation": "https://developers.deepgram.com/reference/get-all-balances",
  "fallbackSymbol": "mic",
  "tintHex": "#1F2937",
  "usagePageURL": "https://console.deepgram.com",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "DEEPGRAM_API_KEY"
      ],
      "help": "Create the key in the Deepgram console at https://console.deepgram.com."
    },
    "settings": [
      {
        "key": "projectId",
        "label": "Project ID",
        "placeholder": "project_id of the project",
        "help": "The project_id of the project whose balance is shown. GET https://api.deepgram.com/v1/projects with the same key lists each project_id.",
        "required": true
      }
    ]
  },
  "requests": [
    {
      "id": "balances",
      "method": "GET",
      "url": "https://api.deepgram.com/v1/projects/{{setting:projectId}}/balances",
      "headers": {
        "Authorization": "Token {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Balance",
      "value": {
        "path": "balances[0].amount"
      },
      "style": "currency",
      "currency": {
        "path": "balances[0].units"
      }
    }
  ]
}

"""##.utf8),
        "deepl-free": Data(##"""
{
  "schema": 1,
  "id": "deepl-free",
  "displayName": "DeepL API Free",
  "vendor": "DeepL",
  "summary": "Characters translated in the current monthly usage period, against the character limit of the DeepL API Free plan.",
  "status": "experimental",
  "documentation": "https://developers.deepl.com/api-reference/usage-and-quota/check-usage-and-limits",
  "fallbackSymbol": "translate",
  "tintHex": "#1F3A5A",
  "usagePageURL": "https://www.deepl.com/your-account/usage",
  "credentials": {
    "secret": {
      "label": "Authentication key",
      "env": [
        "DEEPL_AUTH_KEY"
      ],
      "help": "Authentication key from the API Keys & Limits tab (www.deepl.com/your-account/keys) of your DeepL account."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "usage",
      "method": "GET",
      "url": "https://api-free.deepl.com/v2/usage",
      "headers": {
        "Authorization": "DeepL-Auth-Key {{secret}}"
      }
    }
  ],
  "windows": [
    {
      "id": "characters",
      "title": "Characters",
      "kind": "monthly",
      "used": {
        "path": "character_count"
      },
      "limit": {
        "path": "character_limit"
      },
      "note": "{{remaining}} of {{limit}} characters left"
    }
  ],
  "facts": []
}

"""##.utf8),
        "deepl-pro": Data(##"""
{
  "schema": 1,
  "id": "deepl-pro",
  "displayName": "DeepL API Pro",
  "vendor": "DeepL",
  "summary": "Characters used in the current billing period of the DeepL API Pro plan; no limit is shown, because the API returns a placeholder when none is set.",
  "status": "experimental",
  "documentation": "https://developers.deepl.com/api-reference/usage-and-quota/check-usage-and-limits",
  "fallbackSymbol": "translate",
  "tintHex": "#1F3A5A",
  "usagePageURL": "https://www.deepl.com/your-account/usage",
  "credentials": {
    "secret": {
      "label": "Authentication key",
      "env": [
        "DEEPL_AUTH_KEY"
      ],
      "help": "Authentication key from the API Keys & Limits tab (www.deepl.com/your-account/keys) of your DeepL account."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "usage",
      "method": "GET",
      "url": "https://api.deepl.com/v2/usage",
      "headers": {
        "Authorization": "DeepL-Auth-Key {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Characters used",
      "value": {
        "path": "character_count"
      },
      "style": "number"
    },
    {
      "label": "Characters used with this key",
      "value": {
        "path": "api_key_character_count"
      },
      "style": "number"
    },
    {
      "label": "Period ends",
      "value": {
        "path": "end_time"
      },
      "style": "text"
    }
  ]
}

"""##.utf8),
        "deepseek": Data(##"""
{
  "schema": 1,
  "id": "deepseek",
  "displayName": "DeepSeek",
  "vendor": "DeepSeek",
  "summary": "Balance of the DeepSeek API account: total, topped up and granted (not expired).",
  "status": "experimental",
  "documentation": "https://api-docs.deepseek.com/api/get-user-balance/",
  "fallbackSymbol": "cpu",
  "tintHex": "#2563EB",
  "usagePageURL": "https://platform.deepseek.com/",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "DEEPSEEK_API_KEY"
      ]
    },
    "settings": []
  },
  "requests": [
    {
      "id": "balance",
      "method": "GET",
      "url": "https://api.deepseek.com/user/balance",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Balance",
      "value": {
        "path": "balance_infos[0].total_balance"
      },
      "style": "currency",
      "currency": {
        "path": "balance_infos[0].currency"
      }
    },
    {
      "label": "Topped up",
      "value": {
        "path": "balance_infos[0].topped_up_balance"
      },
      "style": "currency",
      "currency": {
        "path": "balance_infos[0].currency"
      }
    },
    {
      "label": "Granted, not expired",
      "value": {
        "path": "balance_infos[0].granted_balance"
      },
      "style": "currency",
      "currency": {
        "path": "balance_infos[0].currency"
      }
    }
  ]
}

"""##.utf8),
        "elevenlabs": Data(##"""
{
  "schema": 1,
  "id": "elevenlabs",
  "displayName": "ElevenLabs",
  "vendor": "ElevenLabs",
  "summary": "Characters used against this subscription's character limit.",
  "status": "experimental",
  "documentation": "https://elevenlabs.io/docs/api-reference/user/subscription/get",
  "fallbackSymbol": "waveform",
  "tintHex": "#111827",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "ELEVENLABS_API_KEY"
      ],
      "help": "Create the key at https://elevenlabs.io/app/settings/api-keys."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "subscription",
      "method": "GET",
      "url": "https://api.elevenlabs.io/v1/user/subscription",
      "headers": {
        "xi-api-key": "{{secret}}"
      }
    }
  ],
  "plan": {
    "from": "subscription",
    "path": "tier",
    "style": "capitalized"
  },
  "windows": [
    {
      "id": "characters",
      "title": "Characters",
      "kindFrom": {
        "path": "character_refresh_period",
        "map": {
          "monthly_period": "monthly"
        }
      },
      "used": {
        "path": "character_count"
      },
      "limit": {
        "path": "character_limit"
      },
      "resetsAt": {
        "path": "next_character_count_reset_unix",
        "format": "epochSeconds"
      },
      "note": "{{remaining}} of {{limit}} characters left"
    }
  ],
  "facts": []
}

"""##.utf8),
        "featherless-credits": Data(##"""
{
  "schema": 1,
  "id": "featherless-credits",
  "displayName": "Featherless AI credits",
  "vendor": "Featherless AI",
  "summary": "Credit balance of a Featherless AI account, and the part reserved for requests in flight.",
  "status": "experimental",
  "documentation": "https://featherless.ai/docs/api-reference-credits",
  "fallbackSymbol": "creditcard",
  "tintHex": "#7C3AED",
  "credentials": {
    "secret": {
      "label": "Admin API key",
      "env": ["FEATHERLESS_API_KEY"],
      "help": "An API key that belongs to an organization Admin; keys of other members get HTTP 403 on this route."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "balance",
      "method": "GET",
      "url": "https://api.featherless.ai/credits/balance",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Available credit",
      "value": { "path": "available_usd" },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Balance",
      "value": { "path": "balance_usd" },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Reserved for requests in flight",
      "value": { "path": "reserved_usd" },
      "style": "currency",
      "currency": "USD"
    }
  ]
}

"""##.utf8),
        "linkup": Data(##"""
{
  "schema": 1,
  "id": "linkup",
  "displayName": "Linkup",
  "vendor": "Linkup",
  "summary": "Prepaid balance left on the account.",
  "status": "experimental",
  "documentation": "https://docs.linkup.so/api-reference/credits/creditsbalance",
  "fallbackSymbol": "link",
  "tintHex": "#3730A3",
  "usagePageURL": "https://app.linkup.so/organization/billing",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "LINKUP_API_KEY"
      ],
      "help": "Create the key at https://app.linkup.so."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "balance",
      "method": "GET",
      "url": "https://api.linkup.so/v1/credits/balance",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Balance",
      "value": {
        "path": "balance"
      },
      "style": "currency",
      "currency": "USD"
    }
  ]
}

"""##.utf8),
        "mistral-spend-limit": Data(##"""
{
  "schema": 1,
  "id": "mistral-spend-limit",
  "displayName": "Mistral AI monthly spending limit",
  "vendor": "Mistral AI",
  "summary": "Monthly spending limit of a Mistral AI organization and the usage counted against it, read with an Admin API key.",
  "status": "experimental",
  "documentation": "https://docs.mistral.ai/openapi.yaml",
  "fallbackSymbol": "gauge",
  "tintHex": "#FA520F",
  "usagePageURL": "https://admin.mistral.ai/organization/billing",
  "credentials": {
    "secret": {
      "label": "Admin API key",
      "env": [
        "MISTRAL_ADMIN_API_KEY"
      ],
      "help": "Create an Admin API key in the Mistral Backoffice; the Admin API is available only on Enterprise plans."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "spendLimit",
      "method": "GET",
      "url": "https://api.mistral.ai/v1/admin/spend-limit",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [
    {
      "id": "monthly-limit",
      "title": "Monthly spending limit",
      "kind": "monthly",
      "used": {
        "path": "limits.completion.total_usage"
      },
      "limit": {
        "path": "limits.completion.usage_limit"
      },
      "note": "{{remaining}} of {{limit}} left this month"
    }
  ],
  "facts": [
    {
      "label": "Used against the limit",
      "value": {
        "path": "limits.completion.total_usage"
      },
      "style": "currency",
      "currency": {
        "path": "limits.currency"
      }
    },
    {
      "label": "Monthly limit reached",
      "value": {
        "path": "limits.completion.monthly_limit_reached"
      },
      "style": "yesNo"
    },
    {
      "label": "No monthly limit configured",
      "value": {
        "path": "limits.completion.no_monthly_limit"
      },
      "style": "yesNo"
    }
  ]
}

"""##.utf8),
        "moonshot-cn": Data(##"""
{
  "schema": 1,
  "id": "moonshot-cn",
  "displayName": "Moonshot (Kimi API, China platform)",
  "vendor": "Moonshot AI",
  "summary": "Available, voucher and cash balance on the China platform of the Kimi API (platform.kimi.com keys).",
  "status": "experimental",
  "documentation": "https://platform.kimi.com/docs/api/balance",
  "fallbackSymbol": "moon",
  "tintHex": "#0F172A",
  "usagePageURL": "https://platform.kimi.com/",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "MOONSHOT_CN_API_KEY"
      ],
      "help": "Create it on the API keys page, https://platform.kimi.com/console/api-keys; a key from platform.kimi.ai gets HTTP 401 on this host."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "balance",
      "method": "GET",
      "url": "https://api.moonshot.cn/v1/users/me/balance",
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
        "path": "data.available_balance"
      },
      "style": "currency",
      "currency": "CNY"
    },
    {
      "label": "Voucher balance",
      "value": {
        "path": "data.voucher_balance"
      },
      "style": "currency",
      "currency": "CNY"
    },
    {
      "label": "Cash balance",
      "value": {
        "path": "data.cash_balance"
      },
      "style": "currency",
      "currency": "CNY"
    }
  ]
}

"""##.utf8),
        "moonshot": Data(##"""
{
  "schema": 1,
  "id": "moonshot",
  "displayName": "Moonshot (Kimi API, international)",
  "vendor": "Moonshot AI",
  "summary": "Available, voucher and cash balance on the international Kimi API platform (platform.kimi.ai keys).",
  "status": "experimental",
  "documentation": "https://platform.kimi.ai/docs/api/balance",
  "fallbackSymbol": "moon",
  "tintHex": "#0F172A",
  "usagePageURL": "https://platform.kimi.ai/",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "MOONSHOT_API_KEY"
      ],
      "help": "Create it on the API keys page, https://platform.kimi.ai/console/api-keys; a key from platform.kimi.com gets HTTP 401 on this host."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "balance",
      "method": "GET",
      "url": "https://api.moonshot.ai/v1/users/me/balance",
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
        "path": "data.available_balance"
      },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Voucher balance",
      "value": {
        "path": "data.voucher_balance"
      },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Cash balance",
      "value": {
        "path": "data.cash_balance"
      },
      "style": "currency",
      "currency": "USD"
    }
  ]
}

"""##.utf8),
        "openrouter-credits": Data(##"""
{
  "schema": 1,
  "id": "openrouter-credits",
  "displayName": "OpenRouter credits",
  "vendor": "OpenRouter",
  "summary": "Credits bought and used on the OpenRouter account. Needs a management key.",
  "status": "experimental",
  "documentation": "https://openrouter.ai/docs/api/api-reference/credits/get-remaining-credits",
  "fallbackSymbol": "dollarsign.circle",
  "tintHex": "#6366F1",
  "usagePageURL": "https://openrouter.ai/settings/credits",
  "credentials": {
    "secret": {
      "label": "Management API key",
      "env": [
        "OPENROUTER_MANAGEMENT_KEY"
      ],
      "help": "A management key from https://openrouter.ai/settings/management-keys; a regular API key gets HTTP 403."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "credits",
      "method": "GET",
      "url": "https://openrouter.ai/api/v1/credits",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [
    {
      "id": "credits",
      "title": "Credits",
      "used": {
        "path": "data.total_usage"
      },
      "limit": {
        "path": "data.total_credits"
      },
      "note": "{{remaining}} of {{limit}} credits left"
    }
  ],
  "facts": [
    {
      "label": "Balance",
      "value": {
        "path": "data.total_credits"
      },
      "minus": {
        "path": "data.total_usage"
      },
      "style": "number"
    }
  ]
}

"""##.utf8),
        "openrouter": Data(##"""
{
  "schema": 1,
  "id": "openrouter",
  "displayName": "OpenRouter key",
  "vendor": "OpenRouter",
  "summary": "Spending limit and usage of this one OpenRouter API key.",
  "status": "experimental",
  "documentation": "https://openrouter.ai/docs/api/api-reference/api-keys/get-current-api-key",
  "fallbackSymbol": "key",
  "tintHex": "#6366F1",
  "usagePageURL": "https://openrouter.ai/settings/credits",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "OPENROUTER_API_KEY"
      ],
      "help": "The API key whose spending limit is read."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "key",
      "method": "GET",
      "url": "https://openrouter.ai/api/v1/key",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [
    {
      "id": "key-limit",
      "title": "Key limit",
      "kindFrom": {
        "path": "data.limit_reset",
        "map": {
          "daily": "daily",
          "weekly": "weekly",
          "monthly": "monthly"
        }
      },
      "remaining": {
        "path": "data.limit_remaining"
      },
      "limit": {
        "path": "data.limit"
      },
      "note": "{{remaining}} of {{limit}} USD left"
    }
  ],
  "facts": [
    {
      "label": "Used this month (UTC)",
      "value": {
        "path": "data.usage_monthly"
      },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Used in total",
      "value": {
        "path": "data.usage"
      },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Limit reset",
      "value": {
        "path": "data.limit_reset"
      },
      "style": "capitalized"
    }
  ]
}

"""##.utf8),
        "poe": Data(##"""
{
  "schema": 1,
  "id": "poe",
  "displayName": "Poe",
  "vendor": "Quora",
  "summary": "Points you can spend right now, plan and add-on points together.",
  "status": "experimental",
  "documentation": "https://creator.poe.com/api-reference/getCurrentBalance",
  "fallbackSymbol": "bubble.left.and.bubble.right",
  "tintHex": "#5B21B6",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "POE_API_KEY"
      ],
      "help": "Get your API key at https://poe.com/api/keys."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "balance",
      "method": "GET",
      "url": "https://api.poe.com/usage/current_balance",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Points",
      "value": {
        "path": "current_point_balance"
      },
      "style": "number"
    }
  ]
}

"""##.utf8),
        "requesty": Data(##"""
{
  "schema": 1,
  "id": "requesty",
  "displayName": "Requesty",
  "vendor": "Requesty",
  "summary": "Prepaid USD balance of the organization, read with an admin key.",
  "status": "experimental",
  "documentation": "https://docs.requesty.ai/api-reference/endpoint/manage-org-get",
  "fallbackSymbol": "arrow.triangle.branch",
  "tintHex": "#4F46E5",
  "usagePageURL": "https://app.requesty.ai/settings/billing",
  "credentials": {
    "secret": {
      "label": "Admin API key",
      "env": [
        "REQUESTY_API_KEY"
      ],
      "help": "Create it at https://app.requesty.ai/api-keys; the vendor says the API Key Management endpoints need an admin key, which is an API key with manage permissions."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "org",
      "method": "GET",
      "url": "https://api-v2.requesty.ai/v1/manage/org",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Organization balance",
      "value": {
        "path": "balance"
      },
      "style": "currency",
      "currency": "USD"
    }
  ]
}

"""##.utf8),
        "rev-ai": Data(##"""
{
  "schema": 1,
  "id": "rev-ai",
  "displayName": "Rev AI",
  "vendor": "Rev AI",
  "summary": "Free, purchased and total balances of the developer account, in US dollars.",
  "status": "experimental",
  "documentation": "https://docs.rev.ai/api/asynchronous/reference/accounts/getaccount",
  "fallbackSymbol": "mic",
  "tintHex": "#0B5563",
  "credentials": {
    "secret": {
      "label": "Access token",
      "env": [
        "REVAI_ACCESS_TOKEN"
      ],
      "help": "Access token generated on the Access Token page of your Rev AI account; the account may hold at most two."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "account",
      "method": "GET",
      "url": "https://api.rev.ai/speechtotext/v1/account",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Total balance",
      "value": {
        "path": "total_balance"
      },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Free balance",
      "value": {
        "path": "free_balance"
      },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Purchased balance",
      "value": {
        "path": "purchased_balance"
      },
      "style": "currency",
      "currency": "USD"
    }
  ]
}

"""##.utf8),
        "siliconflow": Data(##"""
{
  "schema": 1,
  "id": "siliconflow",
  "displayName": "SiliconFlow",
  "vendor": "SiliconFlow",
  "summary": "Account balance on SiliconFlow (api.siliconflow.com). The vendor does not state the currency.",
  "status": "experimental",
  "documentation": "https://docs.siliconflow.com/en/api-reference/userinfo/get-user-info",
  "fallbackSymbol": "cube",
  "tintHex": "#7C3AED",
  "usagePageURL": "https://cloud.siliconflow.com/",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "SILICONFLOW_API_KEY"
      ],
      "help": "The API key from https://cloud.siliconflow.com/account/ak."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "userinfo",
      "method": "GET",
      "url": "https://api.siliconflow.com/v1/user/info",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [],
  "facts": [
    {
      "label": "Total balance",
      "value": {
        "path": "data.totalBalance"
      },
      "style": "number"
    },
    {
      "label": "Balance",
      "value": {
        "path": "data.balance"
      },
      "style": "number"
    },
    {
      "label": "Charge balance",
      "value": {
        "path": "data.chargeBalance"
      },
      "style": "number"
    }
  ]
}

"""##.utf8),
        "tavily": Data(##"""
{
  "schema": 1,
  "id": "tavily",
  "displayName": "Tavily",
  "vendor": "Tavily",
  "summary": "API credits used this billing period, for the plan and for this key.",
  "status": "experimental",
  "documentation": "https://docs.tavily.com/documentation/api-reference/endpoint/usage",
  "fallbackSymbol": "magnifyingglass",
  "tintHex": "#0F766E",
  "usagePageURL": "https://app.tavily.com",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [
        "TAVILY_API_KEY"
      ],
      "help": "Create the key at https://app.tavily.com."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "usage",
      "method": "GET",
      "url": "https://api.tavily.com/usage",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "plan": {
    "from": "usage",
    "path": "account.current_plan",
    "style": "capitalized"
  },
  "windows": [
    {
      "id": "plan",
      "title": "Plan credits",
      "kind": "monthly",
      "used": {
        "path": "account.plan_usage"
      },
      "limit": {
        "path": "account.plan_limit"
      },
      "note": "{{remaining}} of {{limit}} credits left"
    },
    {
      "id": "key",
      "title": "This API key",
      "kind": "monthly",
      "used": {
        "path": "key.usage"
      },
      "limit": {
        "path": "key.limit"
      },
      "note": "{{remaining}} of {{limit}} credits left"
    }
  ],
  "facts": []
}

"""##.utf8),
        "venice": Data(##"""
{
  "schema": 1,
  "id": "venice",
  "displayName": "Venice AI",
  "vendor": "Venice AI",
  "summary": "DIEM left in the current epoch, which refreshes at 00:00 UTC, and the USD balance of the account.",
  "status": "experimental",
  "documentation": "https://docs.venice.ai/api-reference/endpoint/billing/balance",
  "fallbackSymbol": "sparkles",
  "tintHex": "#1D4ED8",
  "usagePageURL": "https://venice.ai/settings/api",
  "credentials": {
    "secret": {
      "label": "Admin API key",
      "env": [
        "VENICE_API_KEY"
      ],
      "help": "Create it at https://venice.ai/settings/api and use an admin key, because the vendor says inference keys can only call inference endpoints."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "balance",
      "method": "GET",
      "url": "https://api.venice.ai/api/v1/billing/balance",
      "headers": {
        "Authorization": "Bearer {{secret}}"
      }
    }
  ],
  "windows": [
    {
      "id": "diem",
      "title": "DIEM this epoch",
      "kind": "daily",
      "remaining": {
        "path": "balances.diem"
      },
      "limit": {
        "path": "diemEpochAllocation"
      },
      "resetsAt": {
        "rule": "nextMidnightUTC"
      },
      "note": "{{remaining}} of {{limit}} DIEM left"
    }
  ],
  "facts": [
    {
      "label": "Can make requests",
      "value": {
        "path": "canConsume"
      },
      "style": "yesNo"
    },
    {
      "label": "USD balance",
      "value": {
        "path": "balances.usd"
      },
      "style": "currency",
      "currency": "USD"
    },
    {
      "label": "Consumption currency",
      "value": {
        "path": "consumptionCurrency"
      },
      "style": "text"
    }
  ]
}

"""##.utf8),
        "zhipu-bigmodel": Data(##"""
{
  "schema": 1,
  "id": "zhipu-bigmodel",
  "displayName": "Zhipu BigModel Coding Plan",
  "vendor": "Zhipu AI",
  "summary": "Token usage of a personal GLM Coding Plan in the current five-hour window, on the BigModel platform.",
  "status": "experimental",
  "documentation": "https://github.com/zai-org/zai-coding-plugins/blob/main/plugins/glm-plan-usage/skills/usage-query-skill/scripts/query-usage.mjs",
  "fallbackSymbol": "brain",
  "tintHex": "#0F766E",
  "credentials": {
    "secret": {
      "label": "API key",
      "env": [],
      "help": "Create it under Personal Coding Plan > Plan Overview at https://bigmodel.cn/coding-plan/personal/overview; a Team Plan member uses the key from Team Coding Plan > My Plan."
    },
    "settings": []
  },
  "requests": [
    {
      "id": "quotaLimit",
      "method": "GET",
      "url": "https://open.bigmodel.cn/api/monitor/usage/quota/limit",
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

"""##.utf8),
    ]

    static let specs: [DeclarativeProvider.ShippedSpec] = [
        ShippedSpec(kind: .synthetic, definitionID: "synthetic", defaultKeychainService: "Cupo Synthetic API key", definitionData: data["synthetic"]!),
        ShippedSpec(kind: .deepInfra, definitionID: "deepinfra", defaultKeychainService: "Cupo DeepInfra API key", definitionData: data["deepinfra"]!),
        ShippedSpec(kind: .stepFun, definitionID: "stepfun", defaultKeychainService: "Cupo StepFun API key", definitionData: data["stepfun"]!),
        ShippedSpec(kind: .resembleAI, definitionID: "resemble-ai", defaultKeychainService: "Cupo Resemble AI API key", definitionData: data["resemble-ai"]!),
        ShippedSpec(kind: .vercelAIGateway, definitionID: "vercel-ai-gateway", defaultKeychainService: "Cupo Vercel AI Gateway API key", definitionData: data["vercel-ai-gateway"]!),
        ShippedSpec(kind: .zai, definitionID: "zai", defaultKeychainService: "Cupo Z.AI API key", definitionData: data["zai"]!),
        ShippedSpec(kind: .hyperbolic, definitionID: "hyperbolic", defaultKeychainService: "Cupo Hyperbolic API key", definitionData: data["hyperbolic"]!),
        ShippedSpec(kind: .xaiPrepaidBalance, definitionID: "xai-prepaid-balance", defaultKeychainService: "Cupo xAI management API key", definitionData: data["xai-prepaid-balance"]!),
        ShippedSpec(kind: .novita, definitionID: "novita", defaultKeychainService: "Cupo Novita AI API key", definitionData: data["novita"]!),
        ShippedSpec(kind: .anthropicCostReport, definitionID: "anthropic-cost-report", defaultKeychainService: "Cupo Anthropic Admin API key", definitionData: data["anthropic-cost-report"]!),
        ShippedSpec(kind: .cartesia, definitionID: "cartesia", defaultKeychainService: "Cupo Cartesia Admin API key", definitionData: data["cartesia"]!),
        ShippedSpec(kind: .deepgram, definitionID: "deepgram", defaultKeychainService: "Cupo Deepgram API key", definitionData: data["deepgram"]!),
        ShippedSpec(kind: .deeplFree, definitionID: "deepl-free", defaultKeychainService: "Cupo DeepL Free API key", definitionData: data["deepl-free"]!),
        ShippedSpec(kind: .deeplPro, definitionID: "deepl-pro", defaultKeychainService: "Cupo DeepL Pro API key", definitionData: data["deepl-pro"]!),
        ShippedSpec(kind: .deepseekAccount, definitionID: "deepseek", defaultKeychainService: "Cupo DeepSeek declarative API key", definitionData: data["deepseek"]!),
        ShippedSpec(kind: .elevenLabs, definitionID: "elevenlabs", defaultKeychainService: "Cupo ElevenLabs API key", definitionData: data["elevenlabs"]!),
        ShippedSpec(kind: .featherlessCredits, definitionID: "featherless-credits", defaultKeychainService: "Cupo Featherless Admin API key", definitionData: data["featherless-credits"]!),
        ShippedSpec(kind: .linkup, definitionID: "linkup", defaultKeychainService: "Cupo Linkup API key", definitionData: data["linkup"]!),
        ShippedSpec(kind: .mistralSpendLimit, definitionID: "mistral-spend-limit", defaultKeychainService: "Cupo Mistral Admin API key", definitionData: data["mistral-spend-limit"]!),
        ShippedSpec(kind: .moonshotCN, definitionID: "moonshot-cn", defaultKeychainService: "Cupo Moonshot China API key", definitionData: data["moonshot-cn"]!),
        ShippedSpec(kind: .moonshotInternational, definitionID: "moonshot", defaultKeychainService: "Cupo Moonshot international API key", definitionData: data["moonshot"]!),
        ShippedSpec(kind: .openRouterCredits, definitionID: "openrouter-credits", defaultKeychainService: "Cupo OpenRouter management API key", definitionData: data["openrouter-credits"]!),
        ShippedSpec(kind: .openRouterKey, definitionID: "openrouter", defaultKeychainService: "Cupo OpenRouter key-limit API key", definitionData: data["openrouter"]!),
        ShippedSpec(kind: .poe, definitionID: "poe", defaultKeychainService: "Cupo Poe API key", definitionData: data["poe"]!),
        ShippedSpec(kind: .requesty, definitionID: "requesty", defaultKeychainService: "Cupo Requesty Admin API key", definitionData: data["requesty"]!),
        ShippedSpec(kind: .revAI, definitionID: "rev-ai", defaultKeychainService: "Cupo Rev AI access token", definitionData: data["rev-ai"]!),
        ShippedSpec(kind: .siliconFlowAccount, definitionID: "siliconflow", defaultKeychainService: "Cupo SiliconFlow declarative API key", definitionData: data["siliconflow"]!),
        ShippedSpec(kind: .tavily, definitionID: "tavily", defaultKeychainService: "Cupo Tavily API key", definitionData: data["tavily"]!),
        ShippedSpec(kind: .venice, definitionID: "venice", defaultKeychainService: "Cupo Venice Admin API key", definitionData: data["venice"]!),
        ShippedSpec(kind: .zhipuBigModel, definitionID: "zhipu-bigmodel", defaultKeychainService: "Cupo Zhipu API key", definitionData: data["zhipu-bigmodel"]!),
    ]
}
