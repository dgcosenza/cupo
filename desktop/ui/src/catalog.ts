import type { AgentAccount, AgentTemplate, ProviderDescriptor, ProviderKind } from './types';

function keychainField(placeholder: string, helpLabel = 'API key') {
  return {
    key: 'keychainService',
    label: 'Credential entry',
    placeholder,
    help: `Name of the system credential entry that holds your ${helpLabel}.`,
  };
}

function declarativeProvider(opts: {
  kind: ProviderKind;
  definitionId: string;
  displayName: string;
  vendor: string;
  summary: string;
  windowSummary: string;
  fallbackSymbol: string;
  tintHex: string;
  keychainPlaceholder: string;
  host: string;
  keyLabel?: string;
  usagePageUrl?: string;
  windowsNote?: string;
  extraFields?: ProviderDescriptor['settingsFields'];
}): ProviderDescriptor {
  const keyLabel = opts.keyLabel ?? 'API key';
  return {
    kind: opts.kind,
    definitionId: opts.definitionId,
    displayName: opts.displayName,
    vendor: opts.vendor,
    summary: opts.summary,
    windowSummary: opts.windowSummary,
    fallbackSymbol: opts.fallbackSymbol,
    tintHex: opts.tintHex,
    dataSourceNote: `Experimental. Reads a ${keyLabel} from your system keyring and asks ${opts.host} for this reading. The key is used in memory only and is never stored or logged.`,
    signInHint: `Add a ${keyLabel} to your system keyring to use this agent.`,
    usagePageUrl: opts.usagePageUrl,
    settingsFields: [
      keychainField(opts.keychainPlaceholder, keyLabel),
      ...(opts.extraFields ?? []),
    ],
    windowsNote:
      opts.windowsNote ?? `${opts.displayName} reports labelled facts, not a time window.`,
    isManuallyTracked: false,
  };
}

export const PROVIDER_CATALOG: ProviderDescriptor[] = [
  {
    kind: 'claudeCode',
    displayName: 'Claude Code',
    vendor: 'Anthropic',
    summary: '5-hour session and weekly limits of your Claude plan.',
    windowSummary: '5-hour · Weekly',
    fallbackSymbol: 'staroflife.fill',
    tintHex: '#D97757',
    dataSourceNote:
      'Reads the Claude Code sign-in from your system keyring or ~/.claude/.credentials.json and asks api.anthropic.com for your current usage. The token is used in memory only and is never stored or logged.',
    signInHint: 'Open Claude Code (or run `claude`) to sign in again.',
    usagePageUrl: 'https://claude.ai/settings/usage',
    settingsFields: [
      {
        key: 'keychainService',
        label: 'Keyring service',
        placeholder: 'Claude Code-credentials',
        help: 'Name of the keyring entry holding the Claude Code sign-in.',
      },
      {
        key: 'credentialsPath',
        label: 'Credentials file',
        placeholder: '~/.claude/.credentials.json',
        help: 'Optional path to a .credentials.json file to read instead of the keyring.',
      },
      {
        key: 'cliPath',
        label: 'Claude executable',
        placeholder: 'Detected automatically',
        help: 'Path to the `claude` executable used to renew an expired session.',
      },
    ],
    windowsNote:
      'The 5-hour window starts with your first request after the previous one has ended, and resets five hours later. The weekly limit resets at a fixed time each week.',
    isManuallyTracked: false,
  },
  {
    kind: 'codex',
    displayName: 'Codex',
    vendor: 'OpenAI',
    summary: '5-hour and weekly limits of your ChatGPT plan in Codex.',
    windowSummary: '5-hour · Weekly',
    fallbackSymbol: 'chevron.left.forwardslash.chevron.right',
    tintHex: '#10A37F',
    dataSourceNote:
      'Reads the Codex sign-in from ~/.codex/auth.json and asks chatgpt.com for your Codex rate limits. If the session has expired, Cupo asks the Codex CLI itself for the numbers so the CLI renews its own session.',
    signInHint: 'Run `codex login` to sign in again.',
    usagePageUrl: 'https://chatgpt.com/codex/settings/usage',
    settingsFields: [
      {
        key: 'homePath',
        label: 'Codex home',
        placeholder: '~/.codex',
        help: 'Directory that contains auth.json. Use this to track a second Codex profile.',
      },
      {
        key: 'cliPath',
        label: 'Codex executable',
        placeholder: 'Detected automatically',
        help: 'Path to the `codex` executable used when the stored session has expired.',
      },
    ],
    windowsNote:
      'The 5-hour window starts with your first request after the previous one has ended, and resets five hours later. The weekly limit runs for seven days from its own start.',
    isManuallyTracked: false,
  },
  {
    kind: 'antigravity',
    displayName: 'Antigravity',
    vendor: 'Google',
    summary:
      '5-hour and weekly limits for Google’s Gemini agents and for the Claude and GPT agents it also runs.',
    windowSummary: '5-hour · Weekly — Gemini agents, Claude and GPT agents',
    fallbackSymbol: 'atom',
    tintHex: '#6C5CE7',
    dataSourceNote:
      'Runs the official Antigravity CLI (`agy -p "/usage"`), which reports your quota without starting an agent turn or spending quota. Cupo never reads the Antigravity token.',
    signInHint: 'Open Antigravity or run `agy` to sign in again.',
    settingsFields: [
      {
        key: 'cliPath',
        label: 'Antigravity CLI',
        placeholder: 'Detected automatically',
        help: 'Path to the `agy` executable.',
      },
    ],
    windowsNote:
      'Antigravity runs Google’s own agents and agents from other vendors, and limits them separately: the Gemini agents share one 5-hour window and one weekly limit, and the Claude and GPT agents share another pair. A 5-hour window starts with your first request; while a weekly limit is exhausted, its 5-hour window does not apply.',
    isManuallyTracked: false,
  },
  {
    kind: 'geminiApp',
    displayName: 'Gemini',
    vendor: 'Google',
    summary: '5-hour and weekly quota of your Google Gemini account.',
    windowSummary: '5-hour · Weekly',
    fallbackSymbol: 'sparkle',
    tintHex: '#4E8DF5',
    dataSourceNote:
      'Automatically reads live quota from your Google Gemini OAuth sign-in (~/.gemini/oauth_creds.json) or Antigravity CLI (`agy`) when available, falling back to manual tracking only when unauthenticated.',
    signInHint: 'Run `gemini` or sign in to Antigravity to auto-sync Gemini quota.',
    usagePageUrl: 'https://gemini.google.com/usage',
    settingsFields: [
      {
        key: 'homePath',
        label: 'Gemini home',
        placeholder: '~/.gemini',
        help: 'Directory that contains oauth_creds.json.',
      },
      {
        key: 'cliPath',
        label: 'Gemini or Antigravity CLI',
        placeholder: 'Detected automatically',
        help: 'Optional path to the `gemini` or `agy` executable.',
      },
    ],
    windowsNote:
      'Cupo detects your Gemini quota automatically from Google Code Assist or Antigravity when signed in, and falls back to manual 5-hour and weekly tracking when unauthenticated.',
    isManuallyTracked: false,
  },
  {
    kind: 'geminiCLI',
    displayName: 'Gemini CLI',
    vendor: 'Google',
    summary: 'Per-model quota of Gemini CLI when signed in with a Google account.',
    windowSummary: 'Per-model quota',
    fallbackSymbol: 'terminal.fill',
    tintHex: '#1A73E8',
    dataSourceNote:
      'Reads the Gemini CLI sign-in from ~/.gemini/oauth_creds.json, renews the short-lived Google access token in memory exactly as the CLI does, and asks Google’s Code Assist service for your per-model quota. Nothing is written back to disk.',
    signInHint: 'Run `gemini` and sign in with Google.',
    settingsFields: [
      {
        key: 'homePath',
        label: 'Gemini home',
        placeholder: '~/.gemini',
        help: 'Directory that contains oauth_creds.json.',
      },
      {
        key: 'cliPath',
        label: 'Gemini executable',
        placeholder: 'Detected automatically',
        help: 'Path to the `gemini` executable. Cupo reads the CLI’s public OAuth client from its install folder.',
      },
    ],
    windowsNote:
      'Each model has its own request quota. Models that share a quota are shown together.',
    isManuallyTracked: false,
  },
  {
    kind: 'grokBuild',
    displayName: 'Grok Build',
    vendor: 'xAI',
    summary: 'Weekly credit usage of your Grok plan.',
    windowSummary: 'Weekly',
    fallbackSymbol: 'hammer.fill',
    mark: 'xAI',
    tintHex: '#475569',
    dataSourceNote:
      'Reads the Grok CLI sign-in from ~/.grok/auth.json and asks the Grok CLI service (cli-chat-proxy.grok.com) for your weekly credit usage. If the session has expired, Cupo runs `grok models` so the official CLI renews it.',
    signInHint: 'Run `grok login` to sign in again.',
    settingsFields: [
      {
        key: 'homePath',
        label: 'Grok home',
        placeholder: '~/.grok',
        help: 'Directory that contains auth.json.',
      },
      {
        key: 'cliPath',
        label: 'Grok executable',
        placeholder: 'Detected automatically',
        help: 'Path to the `grok` executable used to renew an expired session.',
      },
    ],
    windowsNote: 'Grok meters usage as credits over a weekly period that all Grok products draw from.',
    isManuallyTracked: false,
  },
  {
    kind: 'grokBot',
    displayName: 'Grok Bot',
    vendor: 'xAI',
    summary: 'Weekly usage as last reported by the Grok Bot app.',
    windowSummary: 'Weekly',
    fallbackSymbol: 'cpu',
    tintHex: '#0F766E',
    dataSourceNote:
      'Reads the weekly-usage cache that the Grok Bot app keeps locally. No network request is made, so the reading is as fresh as the app’s own last update.',
    signInHint: 'Open Grok Bot and sign in.',
    settingsFields: [
      {
        key: 'supportPath',
        label: 'Grok Bot data folder',
        placeholder: '~/.config/Grok Bot',
        help: 'Folder where the Grok Bot app stores its data.',
      },
    ],
    windowsNote: 'Grok Bot reports one weekly allowance and the time it resets.',
    isManuallyTracked: false,
  },
  {
    kind: 'openCode',
    displayName: 'OpenCode',
    vendor: 'OpenCode',
    summary:
      'Tokens and cost recorded by OpenCode, the allowance of its OpenRouter key, and your own budgets.',
    windowSummary: 'Usage · Provider allowance · Budgets',
    fallbackSymbol: 'curlybraces',
    tintHex: '#6B7280',
    dataSourceNote:
      'Reads token counts and cost from OpenCode’s local SQLite database read-only. When an OpenRouter key is saved for OpenCode, Cupo also asks openrouter.ai what that key has left. The key is used in memory only.',
    signInHint: 'Run `opencode` once so that it creates its database.',
    settingsFields: [
      {
        key: 'dailyTokenBudget',
        label: 'Daily token budget',
        placeholder: 'None',
        help: 'Optional. A number of tokens per day, such as 5M or 250k.',
      },
      {
        key: 'weeklyTokenBudget',
        label: 'Weekly token budget',
        placeholder: 'None',
        help: 'Optional. A number of tokens per week, such as 100M.',
      },
      {
        key: 'databasePath',
        label: 'OpenCode database',
        placeholder: '~/.local/share/opencode/opencode.db',
        help: 'Path to OpenCode’s SQLite database file.',
      },
      {
        key: 'keysFilePath',
        label: 'Provider keys file',
        placeholder: '~/.config/opencode/keys.env',
        help: 'Optional env file holding OPENROUTER_API_KEY.',
      },
    ],
    windowsNote:
      'OpenCode sets no usage windows of its own: the limits come from the provider behind each model. Cupo shows what OpenCode recorded, the daily allowance of OpenRouter’s free models, and the daily or weekly token budget you set.',
    isManuallyTracked: false,
  },
  {
    kind: 'gitHubCopilot',
    displayName: 'GitHub Copilot',
    vendor: 'GitHub',
    summary: 'Monthly allowances for chat, completions and premium requests.',
    windowSummary: 'Monthly',
    fallbackSymbol: 'chevron.left.forwardslash.chevron.right',
    tintHex: '#6E40C9',
    dataSourceNote:
      'Asks the GitHub CLI (`gh`) for the token of the account it is signed in to, and asks api.github.com what that account’s Copilot allowances have left. The token is used in memory only.',
    signInHint: 'Install the GitHub CLI and run `gh auth login`.',
    usagePageUrl: 'https://github.com/settings/copilot',
    settingsFields: [
      {
        key: 'cliPath',
        label: 'GitHub CLI',
        placeholder: 'gh',
        help: 'Path to the `gh` command. Leave empty to find it automatically.',
      },
    ],
    windowsNote:
      'Copilot’s allowances renew at the start of each month (UTC). Cupo shows every allowance your plan limits: chat messages, code completions and premium requests.',
    isManuallyTracked: false,
  },
  {
    kind: 'museCode',
    displayName: 'Muse Code',
    vendor: 'Meta',
    summary: '5-hour and weekly limits of your Meta Muse Code plan.',
    windowSummary: '5-hour · Weekly',
    fallbackSymbol: 'sparkles',
    mark: 'metaMuse',
    tintHex: '#0668E1',
    dataSourceNote:
      'Reads your `muse login` device-code session from ~/.config/muse (or %APPDATA%\\muse), the OS credential store (`ai.meta.dev.credentials`), or environment variables and queries api.meta.ai in memory only. Falls back to `muse usage`, local session logs, or manual tracking when signed out.',
    signInHint:
      'Run `muse login` to sign in with a device-code session (`dca:` token), or track usage manually until signed in.',
    usagePageUrl: 'https://dev.meta.ai',
    settingsFields: [
      {
        key: 'configDir',
        label: 'Muse config directory',
        placeholder: '~/.config/muse',
        help: 'Optional directory containing auth.json, credentials.json, or settings.json.',
      },
      {
        key: 'binaryPath',
        label: 'Muse executable',
        placeholder: 'Detected automatically',
        help: 'Optional path to the `muse` CLI executable.',
      },
      {
        key: 'planName',
        label: 'Plan (optional)',
        placeholder: 'Everyday, High, Power, Maximum, Contributor, Free',
        help: 'Optional plan name shown during manual tracking; live sign-in overrides this automatically.',
      },
    ],
    windowsNote:
      'Muse Code meters usage over a rolling 5-hour window and optional weekly limits. When signed out, you can track usage manually and Cupo upgrades automatically as soon as you run `muse login`.',
    isManuallyTracked: false,
  },
  {
    kind: 'openRouter',
    displayName: 'OpenRouter',
    vendor: 'OpenRouter',
    summary: 'Experimental. Spending limit, usage and credit of an OpenRouter API key.',
    windowSummary: 'Key limit',
    fallbackSymbol: 'key',
    tintHex: '#6366F1',
    dataSourceNote:
      'Experimental. Reads an OpenRouter API key from your system keyring and asks openrouter.ai what that key has left. The key is used in memory only.',
    signInHint: 'Save an OpenRouter API key in your system keyring to use this agent.',
    usagePageUrl: 'https://openrouter.ai/settings/credits',
    settingsFields: [keychainField('Cupo OpenRouter API key', 'OpenRouter API key')],
    windowsNote:
      'The key’s own spending limit becomes a window when the key has one. Credit and usage are shown as facts.',
    isManuallyTracked: false,
  },
  {
    kind: 'deepSeek',
    displayName: 'DeepSeek',
    vendor: 'DeepSeek',
    summary: 'Experimental. Balance of a DeepSeek API account.',
    windowSummary: 'Balance',
    fallbackSymbol: 'cpu',
    tintHex: '#2563EB',
    dataSourceNote:
      'Experimental. Reads a DeepSeek API key from your system keyring and asks api.deepseek.com for the account balance. The key is used in memory only.',
    signInHint: 'Save a DeepSeek API key in your system keyring to use this agent.',
    usagePageUrl: 'https://platform.deepseek.com/',
    settingsFields: [keychainField('Cupo DeepSeek API key', 'DeepSeek API key')],
    windowsNote: 'No usage window is reported; the account balance is shown as facts.',
    isManuallyTracked: false,
  },
  {
    kind: 'moonshot',
    displayName: 'Moonshot AI',
    vendor: 'Moonshot AI',
    summary: 'Experimental. Balance of your Moonshot AI (Kimi platform) account.',
    windowSummary: 'Balance',
    fallbackSymbol: 'moon.stars.fill',
    tintHex: '#1E293B',
    dataSourceNote:
      'Experimental. Reads a Moonshot API key from your system keyring and asks api.moonshot.ai for your account balance. The key is used in memory only.',
    signInHint: 'Add a Moonshot API key to your system keyring.',
    usagePageUrl: 'https://platform.moonshot.ai/',
    settingsFields: [keychainField('Cupo Moonshot API key', 'Moonshot API key')],
    windowsNote:
      'Moonshot AI reports an account balance, not a time window. Cupo shows the available, voucher and cash balances.',
    isManuallyTracked: false,
  },
  {
    kind: 'siliconFlow',
    displayName: 'SiliconFlow',
    vendor: 'SiliconFlow',
    summary: 'Experimental. Balance and account status of your SiliconFlow account.',
    windowSummary: 'Balance',
    fallbackSymbol: 'drop.fill',
    tintHex: '#7C3AED',
    dataSourceNote:
      'Experimental. Reads a SiliconFlow API key from your system keyring and asks api.siliconflow.com for your account information. The key is used in memory only.',
    signInHint: 'Add a SiliconFlow API key to your system keyring.',
    usagePageUrl: 'https://cloud.siliconflow.com/',
    settingsFields: [keychainField('Cupo SiliconFlow API key', 'SiliconFlow API key')],
    windowsNote:
      'SiliconFlow reports an account balance and status, not a time window. Cupo shows the balance, charge balance, total balance and status.',
    isManuallyTracked: false,
  },
  declarativeProvider({
    kind: 'synthetic',
    definitionId: 'synthetic',
    displayName: 'Synthetic',
    vendor: 'Synthetic',
    summary: 'Experimental. Subscription quota and renewal time reported by the Synthetic API.',
    windowSummary: 'Quota',
    fallbackSymbol: 'square.stack.3d.up',
    tintHex: '#374151',
    keychainPlaceholder: 'Cupo Synthetic API key',
    host: 'api.synthetic.new',
    windowsNote:
      'Synthetic reports a subscription quota with the used and remaining amounts shown in the window note.',
  }),
  declarativeProvider({
    kind: 'deepInfra',
    definitionId: 'deepinfra',
    displayName: 'DeepInfra balance',
    vendor: 'DeepInfra',
    summary: 'Experimental. Funds ready to spend and recent usage on a DeepInfra account.',
    windowSummary: 'Balance',
    fallbackSymbol: 'creditcard',
    tintHex: '#0F6FFF',
    keychainPlaceholder: 'Cupo DeepInfra API key',
    host: 'api.deepinfra.com',
  }),
  declarativeProvider({
    kind: 'stepFun',
    definitionId: 'stepfun',
    displayName: 'StepFun',
    vendor: 'StepFun',
    summary: 'Experimental. Available balance and account totals on a StepFun account.',
    windowSummary: 'Balance',
    fallbackSymbol: 'creditcard',
    tintHex: '#374151',
    keychainPlaceholder: 'Cupo StepFun API key',
    host: 'api.stepfun.com',
  }),
  declarativeProvider({
    kind: 'resembleAI',
    definitionId: 'resemble-ai',
    displayName: 'Resemble AI',
    vendor: 'Resemble AI',
    summary: 'Experimental. Wallet balances of a Resemble AI team account, in dollars.',
    windowSummary: 'Balance',
    fallbackSymbol: 'speaker.wave.2',
    tintHex: '#9A3412',
    keychainPlaceholder: 'Cupo Resemble AI API key',
    host: 'app.resemble.ai',
  }),
  declarativeProvider({
    kind: 'vercelAIGateway',
    definitionId: 'vercel-ai-gateway',
    displayName: 'Vercel AI Gateway',
    vendor: 'Vercel',
    summary: 'Experimental. AI Gateway credits left and used for a Vercel team.',
    windowSummary: 'Credits',
    fallbackSymbol: 'triangle',
    tintHex: '#111111',
    keychainPlaceholder: 'Cupo Vercel AI Gateway API key',
    host: 'ai-gateway.vercel.sh',
    usagePageUrl: 'https://vercel.com/dashboard',
  }),
  declarativeProvider({
    kind: 'zai',
    definitionId: 'zai',
    displayName: 'Z.AI GLM Coding Plan',
    vendor: 'Z.AI',
    summary:
      'Experimental. Token usage of a personal GLM Coding Plan in the current five-hour window.',
    windowSummary: '5-hour',
    fallbackSymbol: 'sparkles',
    tintHex: '#4F46E5',
    keychainPlaceholder: 'Cupo Z.AI API key',
    host: 'api.z.ai',
    windowsNote: 'Z.AI reports token usage in the current five-hour window.',
  }),
  declarativeProvider({
    kind: 'hyperbolic',
    definitionId: 'hyperbolic',
    displayName: 'Hyperbolic credit balance',
    vendor: 'Hyperbolic',
    summary: 'Experimental. Credit balance of a Hyperbolic account, in dollars.',
    windowSummary: 'Balance',
    fallbackSymbol: 'creditcard',
    tintHex: '#0EA5E9',
    keychainPlaceholder: 'Cupo Hyperbolic API key',
    host: 'api.hyperbolic.ai',
  }),
  declarativeProvider({
    kind: 'xaiPrepaidBalance',
    definitionId: 'xai-prepaid-balance',
    displayName: 'xAI prepaid credit',
    vendor: 'xAI',
    summary:
      'Experimental. Prepaid API credit left on one xAI team, read with a management key.',
    windowSummary: 'Balance',
    fallbackSymbol: 'creditcard',
    tintHex: '#111111',
    keychainPlaceholder: 'Cupo xAI management API key',
    keyLabel: 'xAI management API key',
    host: 'management-api.x.ai',
    usagePageUrl: 'https://console.x.ai/team/default/billing',
    extraFields: [
      {
        key: 'teamId',
        label: 'Team ID',
        placeholder: 'team-id',
        help: 'The ID of the xAI team whose prepaid credit is read.',
      },
    ],
  }),
  declarativeProvider({
    kind: 'novita',
    definitionId: 'novita',
    displayName: 'Novita AI balance',
    vendor: 'Novita AI',
    summary:
      'Experimental. Credit balance, top-up balance, credit limit and amount owed on a Novita AI account.',
    windowSummary: 'Balance',
    fallbackSymbol: 'creditcard',
    tintHex: '#4F46E5',
    keychainPlaceholder: 'Cupo Novita AI API key',
    host: 'api.novita.ai',
  }),
  declarativeProvider({
    kind: 'anthropicCostReport',
    definitionId: 'anthropic-cost-report',
    displayName: 'Anthropic API cost this month',
    vendor: 'Anthropic',
    summary:
      'Experimental. Organization Claude API usage cost in the current UTC month from the Admin API.',
    windowSummary: 'Balance',
    fallbackSymbol: 'dollarsign.circle',
    tintHex: '#CC785C',
    keychainPlaceholder: 'Cupo Anthropic Admin API key',
    keyLabel: 'Admin API key',
    host: 'api.anthropic.com',
    usagePageUrl: 'https://platform.claude.com/cost',
  }),
  declarativeProvider({
    kind: 'cartesia',
    definitionId: 'cartesia',
    displayName: 'Cartesia',
    vendor: 'Cartesia',
    summary: 'Experimental. Credits consumed through the Cartesia API in the current UTC month.',
    windowSummary: 'Balance',
    fallbackSymbol: 'waveform',
    tintHex: '#4C1D95',
    keychainPlaceholder: 'Cupo Cartesia Admin API key',
    keyLabel: 'Admin API key',
    host: 'api.cartesia.ai',
    usagePageUrl: 'https://play.cartesia.ai/usage',
  }),
  declarativeProvider({
    kind: 'deepgram',
    definitionId: 'deepgram',
    displayName: 'Deepgram',
    vendor: 'Deepgram',
    summary: 'Experimental. First outstanding balance of one Deepgram project.',
    windowSummary: 'Balance',
    fallbackSymbol: 'mic',
    tintHex: '#1F2937',
    keychainPlaceholder: 'Cupo Deepgram API key',
    host: 'api.deepgram.com',
    usagePageUrl: 'https://console.deepgram.com',
    extraFields: [
      {
        key: 'projectId',
        label: 'Project ID',
        placeholder: 'project_id of the project',
        help: 'The project_id of the Deepgram project whose balance is shown.',
      },
    ],
  }),
  declarativeProvider({
    kind: 'deeplFree',
    definitionId: 'deepl-free',
    displayName: 'DeepL API Free',
    vendor: 'DeepL',
    summary: 'Experimental. Characters translated in the current monthly usage period.',
    windowSummary: 'Monthly',
    fallbackSymbol: 'translate',
    tintHex: '#1F3A5A',
    keychainPlaceholder: 'Cupo DeepL Free API key',
    keyLabel: 'Authentication key',
    host: 'api-free.deepl.com',
    usagePageUrl: 'https://www.deepl.com/your-account/usage',
    windowsNote: 'DeepL API Free reports Characters.',
  }),
  declarativeProvider({
    kind: 'deeplPro',
    definitionId: 'deepl-pro',
    displayName: 'DeepL API Pro',
    vendor: 'DeepL',
    summary: 'Experimental. Characters used in the current billing period of DeepL API Pro.',
    windowSummary: 'Balance',
    fallbackSymbol: 'translate',
    tintHex: '#1F3A5A',
    keychainPlaceholder: 'Cupo DeepL Pro API key',
    keyLabel: 'Authentication key',
    host: 'api.deepl.com',
    usagePageUrl: 'https://www.deepl.com/your-account/usage',
  }),
  declarativeProvider({
    kind: 'deepseekAccount',
    definitionId: 'deepseek',
    displayName: 'DeepSeek API balance',
    vendor: 'DeepSeek',
    summary: 'Experimental. Balance of the DeepSeek API account: total, topped up and granted.',
    windowSummary: 'Balance',
    fallbackSymbol: 'cpu',
    tintHex: '#2563EB',
    keychainPlaceholder: 'Cupo DeepSeek declarative API key',
    host: 'api.deepseek.com',
    usagePageUrl: 'https://platform.deepseek.com/',
  }),
  declarativeProvider({
    kind: 'elevenLabs',
    definitionId: 'elevenlabs',
    displayName: 'ElevenLabs',
    vendor: 'ElevenLabs',
    summary: 'Experimental. Characters used against this subscription character limit.',
    windowSummary: 'Characters',
    fallbackSymbol: 'waveform',
    tintHex: '#111827',
    keychainPlaceholder: 'Cupo ElevenLabs API key',
    host: 'api.elevenlabs.io',
    windowsNote: 'ElevenLabs reports Characters.',
  }),
  declarativeProvider({
    kind: 'featherlessCredits',
    definitionId: 'featherless-credits',
    displayName: 'Featherless AI credits',
    vendor: 'Featherless AI',
    summary: 'Experimental. Credit balance of a Featherless AI account and reserved credits.',
    windowSummary: 'Balance',
    fallbackSymbol: 'creditcard',
    tintHex: '#7C3AED',
    keychainPlaceholder: 'Cupo Featherless Admin API key',
    keyLabel: 'Admin API key',
    host: 'api.featherless.ai',
  }),
  declarativeProvider({
    kind: 'linkup',
    definitionId: 'linkup',
    displayName: 'Linkup',
    vendor: 'Linkup',
    summary: 'Experimental. Prepaid balance left on the account.',
    windowSummary: 'Balance',
    fallbackSymbol: 'link',
    tintHex: '#3730A3',
    keychainPlaceholder: 'Cupo Linkup API key',
    host: 'api.linkup.so',
    usagePageUrl: 'https://app.linkup.so/organization/billing',
  }),
  declarativeProvider({
    kind: 'mistralSpendLimit',
    definitionId: 'mistral-spend-limit',
    displayName: 'Mistral AI monthly spending limit',
    vendor: 'Mistral AI',
    summary: 'Experimental. Monthly spending limit of a Mistral AI organization.',
    windowSummary: 'Monthly',
    fallbackSymbol: 'gauge',
    tintHex: '#FA520F',
    keychainPlaceholder: 'Cupo Mistral Admin API key',
    keyLabel: 'Admin API key',
    host: 'api.mistral.ai',
    usagePageUrl: 'https://admin.mistral.ai/organization/billing',
    windowsNote: 'Mistral AI monthly spending limit reports Monthly spending limit.',
  }),
  declarativeProvider({
    kind: 'moonshotCN',
    definitionId: 'moonshot-cn',
    displayName: 'Moonshot (Kimi API, China platform)',
    vendor: 'Moonshot AI',
    summary: 'Experimental. Available, voucher and cash balance on platform.kimi.com.',
    windowSummary: 'Balance',
    fallbackSymbol: 'moon',
    tintHex: '#0F172A',
    keychainPlaceholder: 'Cupo Moonshot China API key',
    host: 'api.moonshot.cn',
    usagePageUrl: 'https://platform.kimi.com/',
  }),
  declarativeProvider({
    kind: 'moonshotInternational',
    definitionId: 'moonshot',
    displayName: 'Moonshot (Kimi API, international)',
    vendor: 'Moonshot AI',
    summary: 'Experimental. Available, voucher and cash balance on platform.kimi.ai.',
    windowSummary: 'Balance',
    fallbackSymbol: 'moon',
    tintHex: '#0F172A',
    keychainPlaceholder: 'Cupo Moonshot international API key',
    host: 'api.moonshot.ai',
    usagePageUrl: 'https://platform.kimi.ai/',
  }),
  declarativeProvider({
    kind: 'openRouterCredits',
    definitionId: 'openrouter-credits',
    displayName: 'OpenRouter credits',
    vendor: 'OpenRouter',
    summary: 'Experimental. Credits bought and used on the OpenRouter account.',
    windowSummary: 'Credits',
    fallbackSymbol: 'dollarsign.circle',
    tintHex: '#6366F1',
    keychainPlaceholder: 'Cupo OpenRouter management API key',
    keyLabel: 'Management API key',
    host: 'openrouter.ai',
    usagePageUrl: 'https://openrouter.ai/settings/credits',
    windowsNote: 'OpenRouter credits reports Credits.',
  }),
  declarativeProvider({
    kind: 'openRouterKey',
    definitionId: 'openrouter',
    displayName: 'OpenRouter key',
    vendor: 'OpenRouter',
    summary: 'Experimental. Spending limit and usage of this one OpenRouter API key.',
    windowSummary: 'Key limit',
    fallbackSymbol: 'key',
    tintHex: '#6366F1',
    keychainPlaceholder: 'Cupo OpenRouter key-limit API key',
    host: 'openrouter.ai',
    usagePageUrl: 'https://openrouter.ai/settings/credits',
    windowsNote: 'OpenRouter key reports Key limit.',
  }),
  declarativeProvider({
    kind: 'poe',
    definitionId: 'poe',
    displayName: 'Poe',
    vendor: 'Quora',
    summary: 'Experimental. Points you can spend right now, plan and add-on points together.',
    windowSummary: 'Balance',
    fallbackSymbol: 'bubble.left.and.bubble.right',
    tintHex: '#5B21B6',
    keychainPlaceholder: 'Cupo Poe API key',
    host: 'api.poe.com',
  }),
  declarativeProvider({
    kind: 'requesty',
    definitionId: 'requesty',
    displayName: 'Requesty',
    vendor: 'Requesty',
    summary: 'Experimental. Prepaid USD balance of the organization, read with an admin key.',
    windowSummary: 'Balance',
    fallbackSymbol: 'arrow.triangle.branch',
    tintHex: '#4F46E5',
    keychainPlaceholder: 'Cupo Requesty Admin API key',
    keyLabel: 'Admin API key',
    host: 'api-v2.requesty.ai',
    usagePageUrl: 'https://app.requesty.ai/settings/billing',
  }),
  declarativeProvider({
    kind: 'revAI',
    definitionId: 'rev-ai',
    displayName: 'Rev AI',
    vendor: 'Rev AI',
    summary: 'Experimental. Free, purchased and total balances of the developer account, in USD.',
    windowSummary: 'Balance',
    fallbackSymbol: 'mic',
    tintHex: '#0B5563',
    keychainPlaceholder: 'Cupo Rev AI access token',
    keyLabel: 'Access token',
    host: 'api.rev.ai',
  }),
  declarativeProvider({
    kind: 'siliconFlowAccount',
    definitionId: 'siliconflow',
    displayName: 'SiliconFlow API balance',
    vendor: 'SiliconFlow',
    summary: 'Experimental. Account balance on SiliconFlow (api.siliconflow.com).',
    windowSummary: 'Balance',
    fallbackSymbol: 'cube',
    tintHex: '#7C3AED',
    keychainPlaceholder: 'Cupo SiliconFlow declarative API key',
    host: 'api.siliconflow.com',
    usagePageUrl: 'https://cloud.siliconflow.com/',
  }),
  declarativeProvider({
    kind: 'tavily',
    definitionId: 'tavily',
    displayName: 'Tavily',
    vendor: 'Tavily',
    summary: 'Experimental. API credits used this billing period, for the plan and for this key.',
    windowSummary: 'Monthly',
    fallbackSymbol: 'magnifyingglass',
    tintHex: '#0F766E',
    keychainPlaceholder: 'Cupo Tavily API key',
    host: 'api.tavily.com',
    usagePageUrl: 'https://app.tavily.com',
    windowsNote: 'Tavily reports Plan credits, This API key.',
  }),
  declarativeProvider({
    kind: 'venice',
    definitionId: 'venice',
    displayName: 'Venice AI',
    vendor: 'Venice AI',
    summary: 'Experimental. DIEM left in the current epoch (refreshes 00:00 UTC) and USD balance.',
    windowSummary: 'Daily',
    fallbackSymbol: 'sparkles',
    tintHex: '#1D4ED8',
    keychainPlaceholder: 'Cupo Venice Admin API key',
    keyLabel: 'Admin API key',
    host: 'api.venice.ai',
    usagePageUrl: 'https://venice.ai/settings/api',
    windowsNote: 'Venice AI reports DIEM this epoch.',
  }),
  declarativeProvider({
    kind: 'zhipuBigModel',
    definitionId: 'zhipu-bigmodel',
    displayName: 'Zhipu BigModel Coding Plan',
    vendor: 'Zhipu AI',
    summary:
      'Experimental. Token usage of a personal GLM Coding Plan in the current five-hour window.',
    windowSummary: '5-hour',
    fallbackSymbol: 'brain',
    tintHex: '#0F766E',
    keychainPlaceholder: 'Cupo Zhipu API key',
    host: 'open.bigmodel.cn',
    windowsNote: 'Zhipu BigModel Coding Plan reports 5-hour token usage.',
  }),
  {
    kind: 'manual',
    displayName: 'Custom Agent',
    vendor: 'Manual entry',
    summary: 'Track any other agent by entering its windows yourself.',
    windowSummary: 'You define the windows',
    fallbackSymbol: 'slider.horizontal.3',
    tintHex: '#8E8E93',
    dataSourceNote:
      'Nothing is read or sent. You enter the usage and Cupo keeps track of the reset schedule.',
    signInHint: '',
    settingsFields: [],
    windowsNote:
      'You choose how long each window lasts and when it resets. Cupo starts a fresh window at each reset.',
    isManuallyTracked: true,
  },
];

export const AGENT_TEMPLATES: AgentTemplate[] = [
  {
    id: 'cursor',
    displayName: 'Cursor',
    vendor: 'Anysphere',
    summary: 'Included usage per billing month, tracked by hand.',
    fallbackSymbol: 'cursorarrow.rays',
    tintHex: '#6B7280',
    windows: [
      { title: 'Included usage', kind: 'monthly', periodSeconds: 30 * 86_400, followsCalendarMonth: true },
    ],
    planNote:
      'Cursor’s included usage renews on your billing date. Set the reset date to that day; the dashboard shows it.',
    usagePageUrl: 'https://cursor.com/dashboard',
  },
  {
    id: 'windsurf',
    displayName: 'Windsurf',
    vendor: 'Windsurf',
    summary: 'Prompt credits per billing month, tracked by hand.',
    fallbackSymbol: 'wind',
    tintHex: '#0EA5A4',
    windows: [
      { title: 'Prompt credits', kind: 'monthly', periodSeconds: 30 * 86_400, followsCalendarMonth: true },
    ],
    planNote: 'Windsurf’s prompt credits renew on your billing date. Set the reset date to that day.',
  },
  {
    id: 'chatgpt',
    displayName: 'ChatGPT',
    vendor: 'OpenAI',
    summary: 'Chat message limits, tracked by hand. Codex is read automatically as its own agent.',
    fallbackSymbol: 'bubble.left.and.text.bubble.right',
    tintHex: '#10A37F',
    windows: [
      { title: '3-hour window', kind: 'custom', periodSeconds: 3 * 3600 },
      { title: 'Weekly', kind: 'weekly', periodSeconds: 7 * 86_400 },
    ],
    planNote:
      'ChatGPT counts messages per model over a rolling window of a few hours, and some models per week. Keep the windows that apply to your plan and remove the others.',
  },
  {
    id: 'qwen-code',
    displayName: 'Qwen Code',
    vendor: 'Alibaba Cloud',
    summary: 'Requests per day, tracked by hand.',
    fallbackSymbol: 'terminal',
    tintHex: '#615CED',
    windows: [{ title: 'Daily requests', kind: 'daily', periodSeconds: 86_400 }],
    planNote:
      'Qwen Code counts requests per day. Set the reset time to the one your account shows.',
  },
  {
    id: 'kimi',
    displayName: 'Kimi',
    vendor: 'Moonshot AI',
    summary: 'Chat and API usage, tracked by hand.',
    fallbackSymbol: 'moon',
    tintHex: '#0F172A',
    windows: [{ title: 'Daily requests', kind: 'daily', periodSeconds: 86_400 }],
    planNote:
      'Kimi plans differ and may include API and personal chat limits. Set the windows that apply to your plan.',
    usagePageUrl: 'https://platform.kimi.ai/',
  },
  {
    id: 'perplexity',
    displayName: 'Perplexity',
    vendor: 'Perplexity',
    summary: 'Pro searches per day, tracked by hand.',
    fallbackSymbol: 'magnifyingglass',
    tintHex: '#20808D',
    windows: [{ title: 'Pro searches', kind: 'daily', periodSeconds: 86_400 }],
    planNote:
      'Perplexity counts Pro searches per day. Set the reset time to the one your account shows.',
  },
  {
    id: 'kiro',
    displayName: 'Kiro',
    vendor: 'Amazon Web Services',
    summary: 'Credits per billing month, tracked by hand.',
    fallbackSymbol: 'sparkle',
    tintHex: '#7C3AED',
    windows: [
      { title: 'Credits', kind: 'monthly', periodSeconds: 30 * 86_400, followsCalendarMonth: true },
    ],
    planNote: 'Kiro’s credits renew on your billing date. Set the reset date to that day.',
  },
  {
    id: 'augment',
    displayName: 'Augment Code',
    vendor: 'Augment',
    summary: 'Credits per billing month, tracked by hand.',
    fallbackSymbol: 'plus.forwardslash.minus',
    tintHex: '#16A34A',
    windows: [
      { title: 'Credits', kind: 'monthly', periodSeconds: 30 * 86_400, followsCalendarMonth: true },
    ],
    planNote: 'Augment’s credits renew on your billing date. Set the reset date to that day.',
  },
  {
    id: 'factory-droid',
    displayName: 'Factory Droid',
    vendor: 'Factory',
    summary: 'Tokens per billing month, tracked by hand.',
    fallbackSymbol: 'gearshape.2',
    tintHex: '#F97316',
    windows: [
      { title: 'Standard tokens', kind: 'monthly', periodSeconds: 30 * 86_400, followsCalendarMonth: true },
    ],
    planNote: 'Factory’s included tokens renew on your billing date. Set the reset date to that day.',
  },
  {
    id: 'groq',
    displayName: 'Groq',
    vendor: 'Groq',
    summary: 'Daily usage, tracked by hand. Groq has no public balance API.',
    fallbackSymbol: 'bolt.fill',
    tintHex: '#F55036',
    windows: [{ title: 'Daily usage', kind: 'daily', periodSeconds: 86_400 }],
    planNote:
      'Groq has no public balance API, so this agent is tracked by hand. Set the window to match the limit your Groq plan shows.',
    usagePageUrl: 'https://console.groq.com/settings/limits',
  },
  {
    id: 'mistral',
    displayName: 'Mistral',
    vendor: 'Mistral AI',
    summary: 'Monthly usage, tracked by hand.',
    fallbackSymbol: 'wind',
    tintHex: '#FF7000',
    windows: [
      { title: 'Monthly usage', kind: 'monthly', periodSeconds: 30 * 86_400, followsCalendarMonth: true },
    ],
    planNote:
      'Mistral has no public balance API, so this agent is tracked by hand. Set the reset date and window to match your plan.',
    usagePageUrl: 'https://console.mistral.ai/',
  },
];

export interface EditorSymbol {
  name: string;
  title: string;
}

export const EDITOR_SYMBOLS: EditorSymbol[] = [
  { name: 'sparkles', title: 'Sparkles' },
  { name: 'brain', title: 'Brain' },
  { name: 'wand.and.stars', title: 'Wand' },
  { name: 'bolt.fill', title: 'Bolt' },
  { name: 'cpu.fill', title: 'Processor' },
  { name: 'terminal.fill', title: 'Terminal' },
  { name: 'chevron.left.forwardslash.chevron.right', title: 'Code' },
  { name: 'curlybraces', title: 'Braces' },
  { name: 'hammer.fill', title: 'Hammer' },
  { name: 'wrench.and.screwdriver.fill', title: 'Tools' },
  { name: 'gearshape.fill', title: 'Gear' },
  { name: 'puzzlepiece.fill', title: 'Puzzle piece' },
  { name: 'cube.fill', title: 'Cube' },
  { name: 'shippingbox.fill', title: 'Package' },
  { name: 'server.rack', title: 'Server' },
  { name: 'network', title: 'Network' },
  { name: 'bubble.left.and.bubble.right.fill', title: 'Conversation' },
  { name: 'doc.text.fill', title: 'Document' },
  { name: 'waveform', title: 'Waveform' },
  { name: 'eye.fill', title: 'Eye' },
  { name: 'lightbulb.fill', title: 'Idea' },
  { name: 'chart.bar.fill', title: 'Chart' },
  { name: 'cloud.fill', title: 'Cloud' },
  { name: 'paperplane.fill', title: 'Paper plane' },
];

export interface EditorTint {
  title: string;
  hex: string;
}

export const EDITOR_TINTS: EditorTint[] = [
  { title: 'Red', hex: '#FF3B30' },
  { title: 'Orange', hex: '#FF9500' },
  { title: 'Yellow', hex: '#FFCC00' },
  { title: 'Green', hex: '#34C759' },
  { title: 'Teal', hex: '#30B0C7' },
  { title: 'Blue', hex: '#007AFF' },
  { title: 'Indigo', hex: '#5856D6' },
  { title: 'Purple', hex: '#AF52DE' },
  { title: 'Pink', hex: '#FF2D55' },
];

const descriptorMap = new Map<ProviderKind, ProviderDescriptor>(
  PROVIDER_CATALOG.map((d) => [d.kind, d])
);

const templateMap = new Map<string, AgentTemplate>(AGENT_TEMPLATES.map((t) => [t.id, t]));

export function getProviderDescriptor(kind: ProviderKind): ProviderDescriptor {
  return descriptorMap.get(kind) ?? descriptorMap.get('manual')!;
}

export function getAgentTemplate(id?: string | null): AgentTemplate | undefined {
  if (!id) return undefined;
  return templateMap.get(id);
}

export function getAccountIdentity(account: AgentAccount): {
  displayName: string;
  vendor: string;
  tintHex: string;
  fallbackSymbol: string;
  mark?: 'xAI' | 'metaMuse';
  usagePageUrl?: string;
  windowsNote: string;
  dataSourceNote: string;
  signInHint: string;
  isManuallyTracked: boolean;
  templateId?: string;
} {
  const desc = getProviderDescriptor(account.provider);
  const template = getAgentTemplate(account.settings?.templateID);
  if (template) {
    return {
      displayName: template.displayName,
      vendor: template.vendor,
      tintHex: account.tintHex || template.tintHex,
      fallbackSymbol: template.fallbackSymbol,
      usagePageUrl: template.usagePageUrl ?? desc.usagePageUrl,
      windowsNote: template.planNote,
      dataSourceNote: desc.dataSourceNote,
      signInHint: '',
      isManuallyTracked: true,
      templateId: template.id,
    };
  }
  return {
    displayName: desc.displayName,
    vendor: desc.vendor,
    tintHex: account.tintHex || desc.tintHex,
    fallbackSymbol: desc.fallbackSymbol,
    mark: desc.mark,
    usagePageUrl: desc.usagePageUrl,
    windowsNote: desc.windowsNote,
    dataSourceNote: desc.dataSourceNote,
    signInHint: desc.signInHint,
    isManuallyTracked: desc.isManuallyTracked,
  };
}
