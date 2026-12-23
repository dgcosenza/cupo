import { getAccountIdentity, getProviderDescriptor, PROVIDER_CATALOG, AGENT_TEMPLATES } from './catalog';
import { buildDiagnosticsText, WINDOW_NOTES } from './format';
import { OMARCHY_PRESETS } from './theme';
import type {
  AgentAccount,
  AIRewireActionRequest,
  AIRewireStatus,
  AppSettings,
  AppStatePayload,
  DetectionEntry,
  HistoryPoint,
  ManualWindow,
  ManualWindowUpdate,
  QuotaWindow,
  TestConnectionResult,
  TokenTally,
  UsageSnapshot,
} from './types';

const NEVER_ENTERED = '0001-01-01T00:00:00Z';

function isoOffset(nowMs: number, deltaSec: number): string {
  return new Date(nowMs + deltaSec * 1000).toISOString();
}

function estimateLeft(tokens: TokenTally | undefined, usedFraction: number): number | null {
  if (!tokens || usedFraction <= 0.01) return null;
  const fresh = tokens.input + tokens.output + tokens.cacheWrite;
  if (fresh <= 0) return null;
  if (usedFraction >= 1) return 0;
  return Math.round((fresh * (1 - usedFraction)) / usedFraction);
}

function freshCount(tokens?: TokenTally): number | null {
  if (!tokens) return null;
  return tokens.input + tokens.output + tokens.cacheWrite;
}

function makeCurveHistory(
  windows: QuotaWindow[],
  nowMs: number,
  readingAgeSec = 0
): HistoryPoint[] {
  const endMs = nowMs - readingAgeSec * 1000;
  const pts: HistoryPoint[] = [];
  const samples = 48;
  const exponent = 1.4;
  for (const w of windows) {
    if (w.isDisabled || w.reading !== 'current' || !w.resetsAt || !w.duration) continue;
    const resetMs = new Date(w.resetsAt).getTime();
    const startMs = resetMs - w.duration * 1000;
    const spanMs = endMs - startMs;
    if (spanMs <= 0) continue;
    for (let i = 0; i < samples; i++) {
      const progress = i / (samples - 1);
      pts.push({
        windowId: w.id,
        timestamp: new Date(startMs + spanMs * progress).toISOString(),
        usedFraction: w.usedFraction * Math.pow(progress, exponent),
        resetsAt: w.resetsAt,
      });
    }
  }
  pts.sort((a, b) => new Date(a.timestamp).getTime() - new Date(b.timestamp).getTime());
  return pts;
}

export function createDefaultSettings(): AppSettings {
  return {
    refreshIntervalSeconds: 300,
    displayMode: 'remaining',
    appearance: 'dark',
    clockFormat: 'twelveHour',
    menuBarStyle: 'mostConstrained',
    menuBarAccountId: null,
    notificationsEnabled: true,
    warningThresholds: [80, 95],
    notifyOnReset: true,
    notifyOnPace: true,
    showTrayBadge: false,
    hideAccountLabels: true,
    launchAtLogin: false,
    hasCompletedOnboarding: true,
  };
}

/** Rich 13-agent Demo Mode matching macOS DemoCatalog.swift down to every number */
export class DemoBackend {
  private accounts: AgentAccount[] = [];
  private snapshots: Record<string, UsageSnapshot> = {};
  private history: Record<string, HistoryPoint[]> = {};
  private settings: AppSettings = createDefaultSettings();
  private storageWarning: string | null = null;
  private omarchyThemeKey = 'tokyo-night';
  private aiRewire: AIRewireStatus;

  constructor() {
    this.seedDemoData();
    this.aiRewire = {
      available: true,
      running: false,
      sessionCount: 21892,
      memoryFileCount: 173,
      lastRebuiltAt: isoOffset(Date.now(), -18 * 60),
      profile:
        'Senior systems & UI architect. Prefers lean native Rust + TypeScript, crisp Apple-grade design, and Hyprland/Omarchy workflows.',
      profileBytes: 129,
      profileCapBytes: 1375,
      operatingMemory:
        'Active projects: Cupo Desktop (Windows 11 + Linux Hyprland/Omarchy), Hermes shared-brain memory hygiene, zero-bloat local tooling.',
      operatingMemoryBytes: 132,
      operatingMemoryCapBytes: 2200,
      skills: [
        { name: 'cupo-desktop-design', locked: true, sizeBytes: 4210 },
        { name: 'omarchy-hyprland-tuning', locked: true, sizeBytes: 2890 },
        { name: 'rust-tauri-v2-ipc', locked: false, sizeBytes: 3120 },
      ],
      statusText: 'Shared brain healthy · 21,892 sessions indexed across 5 AIs.',
    };
  }

  private seedDemoData() {
    const nowMs = Date.now();
    const FIVE_H = 5 * 3600;
    const DAY = 86_400;
    const WEEK = 7 * DAY;
    const MONTH = 30 * DAY;

    const addDemo = (opts: {
      id: string;
      name: string;
      provider: AgentAccount['provider'];
      isEnabled?: boolean;
      notes?: string;
      settings?: Record<string, string>;
      manualWindows?: ManualWindow[];
      sortIndex: number;
      snapshot: UsageSnapshot;
      readingAgeSec?: number;
    }) => {
      this.accounts.push({
        id: opts.id,
        name: opts.name,
        provider: opts.provider,
        symbolName: null,
        tintHex: null,
        isEnabled: opts.isEnabled ?? true,
        notes: opts.notes ?? '',
        settings: opts.settings ?? {},
        manualWindows: opts.manualWindows ?? [],
        createdAt: isoOffset(nowMs, -30 * DAY + opts.sortIndex * 600),
        sortIndex: opts.sortIndex,
      });
      this.snapshots[opts.id] = opts.snapshot;
      this.history[opts.id] = makeCurveHistory(
        opts.snapshot.windows,
        nowMs,
        opts.readingAgeSec ?? 0
      );
    };

    // 1. Claude Code (Max)
    const claude5hTokens: TokenTally = {
      input: 2_100_000,
      output: 9_300_000,
      cacheRead: 268_000_000,
      cacheWrite: 2_800_000,
    };
    const claudeWkTokens: TokenTally = {
      input: 9_400_000,
      output: 31_000_000,
      cacheRead: 3_090_000_000,
      cacheWrite: 21_000_000,
    };
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000001',
      name: 'Claude Code',
      provider: 'claudeCode',
      notes: 'Primary Max subscription for daily architecture and refactoring.',
      sortIndex: 0,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000001',
        fetchedAt: isoOffset(nowMs, -12),
        lastSuccessAt: isoOffset(nowMs, -12),
        status: { kind: 'ok' },
        source: 'demo',
        planName: 'Max',
        accountLabel: 'alex@cupo.dev',
        facts: [],
        windows: [
          {
            id: 'five_hour',
            kind: 'fiveHour',
            title: '5-hour window',
            usedFraction: 0.42,
            resetsAt: isoOffset(nowMs, 7_800),
            duration: FIVE_H,
            isDisabled: false,
            tokensUsed: freshCount(claude5hTokens),
            tokenBreakdown: claude5hTokens,
            estimatedTokensLeft: estimateLeft(claude5hTokens, 0.42),
            tokensLeftIsExact: false,
            reading: 'current',
          },
          {
            id: 'weekly',
            kind: 'weekly',
            title: 'Weekly',
            usedFraction: 0.61,
            resetsAt: isoOffset(nowMs, 273_600),
            duration: WEEK,
            isDisabled: false,
            tokensUsed: freshCount(claudeWkTokens),
            tokenBreakdown: claudeWkTokens,
            estimatedTokensLeft: estimateLeft(claudeWkTokens, 0.61),
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      },
    });

    // 2. Claude Code — Work account
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000008',
      name: 'Claude Code — Work account for the organization',
      provider: 'claudeCode',
      sortIndex: 1,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000008',
        fetchedAt: isoOffset(nowMs, -15),
        lastSuccessAt: isoOffset(nowMs, -15),
        status: { kind: 'ok' },
        source: 'demo',
        planName: 'Team',
        accountLabel: 'alex@company.example',
        facts: [],
        windows: [
          {
            id: 'five_hour',
            kind: 'fiveHour',
            title: '5-hour window',
            usedFraction: 0.18,
            resetsAt: isoOffset(nowMs, 13_200),
            duration: FIVE_H,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
          {
            id: 'weekly',
            kind: 'weekly',
            title: 'Weekly',
            usedFraction: 0.53,
            resetsAt: isoOffset(nowMs, 300_000),
            duration: WEEK,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      },
    });

    // 3. Codex (Plus)
    const codex5hTokens: TokenTally = {
      input: 1_100_000,
      output: 2_400_000,
      cacheRead: 118_000_000,
      cacheWrite: 6_300_000,
    };
    const codexWkTokens: TokenTally = {
      input: 6_000_000,
      output: 14_000_000,
      cacheRead: 1_480_000_000,
      cacheWrite: 98_000_000,
    };
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000002',
      name: 'Codex',
      provider: 'codex',
      sortIndex: 2,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000002',
        fetchedAt: isoOffset(nowMs, -10),
        lastSuccessAt: isoOffset(nowMs, -10),
        status: { kind: 'ok' },
        source: 'demo',
        planName: 'Plus',
        facts: [{ label: 'Reset credits', value: '2 available' }],
        windows: [
          {
            id: 'five_hour',
            kind: 'fiveHour',
            title: '5-hour window',
            usedFraction: 0.88,
            resetsAt: isoOffset(nowMs, 5_700),
            duration: FIVE_H,
            isDisabled: false,
            tokensUsed: freshCount(codex5hTokens),
            tokenBreakdown: codex5hTokens,
            estimatedTokensLeft: estimateLeft(codex5hTokens, 0.88),
            tokensLeftIsExact: false,
            reading: 'current',
          },
          {
            id: 'weekly',
            kind: 'weekly',
            title: 'Weekly',
            usedFraction: 0.35,
            resetsAt: isoOffset(nowMs, 352_800),
            duration: WEEK,
            isDisabled: false,
            tokensUsed: freshCount(codexWkTokens),
            tokenBreakdown: codexWkTokens,
            estimatedTokensLeft: estimateLeft(codexWkTokens, 0.35),
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      },
    });

    // 4. Codex — Team account (Failed / Stale 3h ago)
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000009',
      name: 'Codex — Team account',
      provider: 'codex',
      sortIndex: 3,
      readingAgeSec: 3 * 3600,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000009',
        fetchedAt: isoOffset(nowMs, -20),
        lastSuccessAt: isoOffset(nowMs, -3 * 3600 - 120),
        status: { kind: 'failed', message: 'Demo mode: the agent did not answer in time.' },
        source: 'demo',
        planName: 'Team',
        facts: [],
        windows: [
          {
            id: 'five_hour',
            kind: 'fiveHour',
            title: '5-hour window',
            usedFraction: 0.64,
            resetsAt: isoOffset(nowMs, 5_100),
            duration: FIVE_H,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
          {
            id: 'weekly',
            kind: 'weekly',
            title: 'Weekly',
            usedFraction: 0.41,
            resetsAt: isoOffset(nowMs, 259_200),
            duration: WEEK,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      },
    });

    // 5. Antigravity (Pro — 2 model groups, 4 windows)
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000003',
      name: 'Antigravity',
      provider: 'antigravity',
      sortIndex: 4,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000003',
        fetchedAt: isoOffset(nowMs, -18),
        lastSuccessAt: isoOffset(nowMs, -18),
        status: { kind: 'ok' },
        source: 'demo',
        planName: 'Pro',
        facts: [],
        windows: [
          {
            id: 'gemini-5h',
            kind: 'fiveHour',
            title: '5-hour window',
            group: 'Gemini Models',
            usedFraction: 0,
            resetsAt: null,
            duration: FIVE_H,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
            note: WINDOW_NOTES.notStarted,
          },
          {
            id: 'gemini-weekly',
            kind: 'weekly',
            title: 'Weekly',
            group: 'Gemini Models',
            usedFraction: 0.45,
            resetsAt: isoOffset(nowMs, 366_000),
            duration: WEEK,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
          {
            id: 'claude-5h',
            kind: 'fiveHour',
            title: '5-hour window',
            group: 'Claude and GPT models',
            usedFraction: 0,
            resetsAt: null,
            duration: FIVE_H,
            isDisabled: true,
            tokensLeftIsExact: false,
            reading: 'current',
          },
          {
            id: 'claude-weekly',
            kind: 'weekly',
            title: 'Weekly',
            group: 'Claude and GPT models',
            usedFraction: 1,
            resetsAt: isoOffset(nowMs, 111_600),
            duration: WEEK,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      },
    });

    // 6. Gemini (Manual — 1 entered, 1 missing)
    const geminiManual: ManualWindow[] = [
      {
        id: 'CA5E0000-0000-4000-8000-000000000121',
        title: '5-hour window',
        kind: 'fiveHour',
        periodSeconds: FIVE_H,
        anchor: isoOffset(nowMs, 9_000),
        usedPercent: 23,
        usedUpdatedAt: isoOffset(nowMs, -1_200),
        followsCalendarMonth: false,
        scheduleIsPlaceholder: false,
      },
      {
        id: 'CA5E0000-0000-4000-8000-000000000122',
        title: 'Weekly',
        kind: 'weekly',
        periodSeconds: WEEK,
        anchor: isoOffset(nowMs, 388_800),
        usedPercent: 0,
        usedUpdatedAt: NEVER_ENTERED,
        followsCalendarMonth: false,
        scheduleIsPlaceholder: true,
      },
    ];
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000011',
      name: 'Gemini',
      provider: 'geminiApp',
      manualWindows: geminiManual,
      sortIndex: 5,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000011',
        fetchedAt: isoOffset(nowMs, -1_200),
        lastSuccessAt: isoOffset(nowMs, -1_200),
        status: { kind: 'ok' },
        source: 'demo',
        facts: [],
        windows: [
          {
            id: `manual:${geminiManual[0].id}`,
            kind: 'fiveHour',
            title: '5-hour window',
            usedFraction: 0.23,
            resetsAt: geminiManual[0].anchor,
            duration: FIVE_H,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
          {
            id: `manual:${geminiManual[1].id}`,
            kind: 'weekly',
            title: 'Weekly',
            usedFraction: 0,
            resetsAt: null,
            duration: WEEK,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'missing',
            note: WINDOW_NOTES.notEntered,
          },
        ],
      },
    });

    // 7. Gemini CLI (Needs Sign-in)
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000004',
      name: 'Gemini CLI',
      provider: 'geminiCLI',
      sortIndex: 6,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000004',
        fetchedAt: isoOffset(nowMs, -25),
        lastSuccessAt: null,
        status: { kind: 'needsAuthentication', message: 'Demo mode: sign-in expired.' },
        source: 'demo',
        planName: 'Pro',
        facts: [],
        windows: [],
      },
    });

    // 8. Grok Build (SuperGrok — 100% exhausted)
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000005',
      name: 'Grok Build',
      provider: 'grokBuild',
      sortIndex: 7,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000005',
        fetchedAt: isoOffset(nowMs, -14),
        lastSuccessAt: isoOffset(nowMs, -14),
        status: { kind: 'ok' },
        source: 'demo',
        planName: 'SuperGrok',
        facts: [],
        windows: [
          {
            id: 'weekly',
            kind: 'weekly',
            title: 'Weekly',
            usedFraction: 1,
            resetsAt: isoOffset(nowMs, 97_200),
            duration: WEEK,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      },
    });

    // 9. Grok Build — Personal (Paused)
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000010',
      name: 'Grok Build — Personal',
      provider: 'grokBuild',
      isEnabled: false,
      sortIndex: 8,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000010',
        fetchedAt: isoOffset(nowMs, -7200),
        lastSuccessAt: isoOffset(nowMs, -7200),
        status: { kind: 'ok' },
        source: 'demo',
        planName: 'SuperGrok',
        facts: [],
        windows: [
          {
            id: 'weekly',
            kind: 'weekly',
            title: 'Weekly',
            usedFraction: 0.27,
            resetsAt: isoOffset(nowMs, 180_000),
            duration: WEEK,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      },
    });

    // 10. Grok Bot (Local cache 3h ago)
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000006',
      name: 'Grok Bot',
      provider: 'grokBot',
      sortIndex: 9,
      readingAgeSec: 3 * 3600 + 600,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000006',
        fetchedAt: isoOffset(nowMs, -30),
        lastSuccessAt: isoOffset(nowMs, -30),
        dataAsOf: isoOffset(nowMs, -(3 * 3600 + 600)),
        status: { kind: 'ok' },
        source: 'localCache',
        planName: 'SuperGrok',
        facts: [],
        windows: [
          {
            id: 'weekly',
            kind: 'weekly',
            title: 'Weekly',
            usedFraction: 0.47,
            resetsAt: isoOffset(nowMs, 345_600),
            duration: WEEK,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      },
    });

    // 11. OpenCode (Facts + exact daily budget)
    const ocTokens: TokenTally = {
      input: 1_200_000,
      output: 2_400_000,
      cacheRead: 38_000_000,
      cacheWrite: 700_000,
    };
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000012',
      name: 'OpenCode',
      provider: 'openCode',
      sortIndex: 10,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000012',
        fetchedAt: isoOffset(nowMs, -16),
        lastSuccessAt: isoOffset(nowMs, -16),
        status: { kind: 'ok' },
        source: 'demo',
        facts: [
          { label: 'Last 5 hours', value: '1.25M tokens · $0.42' },
          { label: 'Today', value: '4.3M tokens · $1.37' },
          { label: 'This week', value: '286M tokens · $8.72' },
          { label: 'OpenRouter plan', value: 'Free tier' },
        ],
        windows: [
          {
            id: 'openrouter_free_daily',
            kind: 'daily',
            title: 'OpenRouter free requests',
            usedFraction: 0.24,
            resetsAt: isoOffset(nowMs, 25_200),
            duration: DAY,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
            note: '38 of 50 requests left today',
          },
          {
            id: 'budget_daily',
            kind: 'daily',
            title: 'Daily token budget',
            usedFraction: 0.86,
            resetsAt: isoOffset(nowMs, 25_200),
            duration: DAY,
            isDisabled: false,
            tokensUsed: freshCount(ocTokens),
            tokenBreakdown: ocTokens,
            estimatedTokensLeft: 700_000,
            tokensLeftIsExact: true,
            reading: 'current',
          },
        ],
      },
    });

    // 12. Cursor (Template manual monthly)
    const cursorManual: ManualWindow[] = [
      {
        id: 'CA5E0000-0000-4000-8000-000000000131',
        title: 'Included usage',
        kind: 'monthly',
        periodSeconds: MONTH,
        anchor: isoOffset(nowMs, 12 * DAY),
        usedPercent: 41,
        usedUpdatedAt: isoOffset(nowMs, -1_200),
        followsCalendarMonth: true,
        scheduleIsPlaceholder: false,
      },
    ];
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000013',
      name: 'Cursor',
      provider: 'manual',
      settings: { templateID: 'cursor' },
      manualWindows: cursorManual,
      sortIndex: 11,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000013',
        fetchedAt: isoOffset(nowMs, -1_200),
        lastSuccessAt: isoOffset(nowMs, -1_200),
        status: { kind: 'ok' },
        source: 'demo',
        facts: [],
        windows: [
          {
            id: `manual:${cursorManual[0].id}`,
            kind: 'monthly',
            title: 'Included usage',
            usedFraction: 0.41,
            resetsAt: cursorManual[0].anchor,
            duration: MONTH,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      },
    });

    // 13. Custom Agent (Manual)
    const customManual: ManualWindow[] = [
      {
        id: 'CA5E0000-0000-4000-8000-000000000101',
        title: '5-hour window',
        kind: 'fiveHour',
        periodSeconds: FIVE_H,
        anchor: isoOffset(nowMs, 10_800),
        usedPercent: 35,
        usedUpdatedAt: isoOffset(nowMs, -1_200),
        followsCalendarMonth: false,
        scheduleIsPlaceholder: false,
      },
      {
        id: 'CA5E0000-0000-4000-8000-000000000102',
        title: 'Weekly',
        kind: 'weekly',
        periodSeconds: WEEK,
        anchor: isoOffset(nowMs, 432_000),
        usedPercent: 20,
        usedUpdatedAt: isoOffset(nowMs, -1_200),
        followsCalendarMonth: false,
        scheduleIsPlaceholder: false,
      },
    ];
    addDemo({
      id: 'CA5E0000-0000-4000-8000-000000000007',
      name: 'Custom Agent',
      provider: 'manual',
      manualWindows: customManual,
      sortIndex: 12,
      snapshot: {
        accountId: 'CA5E0000-0000-4000-8000-000000000007',
        fetchedAt: isoOffset(nowMs, -1_200),
        lastSuccessAt: isoOffset(nowMs, -1_200),
        status: { kind: 'ok' },
        source: 'demo',
        facts: [],
        windows: customManual.map((mw) => ({
          id: `manual:${mw.id}`,
          kind: mw.kind,
          title: mw.title,
          usedFraction: mw.usedPercent / 100,
          resetsAt: mw.anchor,
          duration: mw.periodSeconds,
          isDisabled: false,
          tokensLeftIsExact: false,
          reading: 'current',
        })),
      },
    });
  }

  private buildManualSnapshot(account: AgentAccount): UsageSnapshot {
    const now = new Date().toISOString();
    return {
      accountId: account.id,
      fetchedAt: now,
      lastSuccessAt: now,
      status: { kind: 'ok' },
      source: 'manual',
      facts: [],
      windows: account.manualWindows.map((mw) => {
        const entered = new Date(mw.usedUpdatedAt).getFullYear() > 1971;
        return {
          id: `manual:${mw.id}`,
          kind: mw.kind,
          title: mw.title.trim() || 'Window',
          usedFraction: entered ? mw.usedPercent / 100 : 0,
          resetsAt: mw.scheduleIsPlaceholder ? null : mw.anchor,
          duration: mw.periodSeconds,
          isDisabled: false,
          tokensLeftIsExact: false,
          reading: entered ? 'current' : 'missing',
          note: entered ? null : WINDOW_NOTES.notEntered,
        };
      }),
    };
  }

  getState(): AppStatePayload {
    return {
      accounts: structuredClone(this.accounts),
      snapshots: structuredClone(this.snapshots),
      settings: structuredClone(this.settings),
      storageWarning: this.storageWarning,
      omarchyTheme: OMARCHY_PRESETS[this.omarchyThemeKey] ?? OMARCHY_PRESETS['tokyo-night'],
      platform: {
        os: 'linux',
        label: 'Linux · Hyprland (Omarchy / CachyOS) — Demo Preview',
        desktop: 'Hyprland',
        version: '1.0.0',
        isDemo: true,
        dataDir: '~/.local/share/cupo',
      },
      isDemo: true,
    };
  }

  setOmarchyPreset(key: string) {
    if (OMARCHY_PRESETS[key]) this.omarchyThemeKey = key;
  }

  refreshAll(): AppStatePayload {
    const now = new Date().toISOString();
    for (const acc of this.accounts) {
      if (!acc.isEnabled) continue;
      const snap = this.snapshots[acc.id];
      if (snap && snap.status.kind === 'ok') {
        snap.fetchedAt = now;
        snap.lastSuccessAt = now;
      }
    }
    return this.getState();
  }

  refreshAccount(accountId: string): AppStatePayload {
    const snap = this.snapshots[accountId];
    if (snap && snap.status.kind === 'ok') {
      const now = new Date().toISOString();
      snap.fetchedAt = now;
      snap.lastSuccessAt = now;
    }
    return this.getState();
  }

  saveAccount(account: AgentAccount): AppStatePayload {
    const idx = this.accounts.findIndex((a) => a.id === account.id);
    const saved: AgentAccount = {
      ...structuredClone(account),
      sortIndex: idx >= 0 ? this.accounts[idx].sortIndex : this.accounts.length,
    };
    if (idx >= 0) {
      this.accounts[idx] = saved;
    } else {
      this.accounts.push(saved);
    }
    const id = getAccountIdentity(saved);
    if (id.isManuallyTracked) {
      this.snapshots[saved.id] = this.buildManualSnapshot(saved);
    } else if (!this.snapshots[saved.id]) {
      const nowMs = Date.now();
      this.snapshots[saved.id] = {
        accountId: saved.id,
        fetchedAt: new Date(nowMs).toISOString(),
        lastSuccessAt: new Date(nowMs).toISOString(),
        status: { kind: 'ok' },
        source: 'demo',
        planName: 'Pro',
        facts: [],
        windows: [
          {
            id: 'five_hour',
            kind: 'fiveHour',
            title: '5-hour window',
            usedFraction: 0.24,
            resetsAt: isoOffset(nowMs, 11_400),
            duration: 5 * 3600,
            isDisabled: false,
            tokensLeftIsExact: false,
            reading: 'current',
          },
        ],
      };
    }
    return this.getState();
  }

  deleteAccount(accountId: string): AppStatePayload {
    this.accounts = this.accounts.filter((a) => a.id !== accountId);
    delete this.snapshots[accountId];
    delete this.history[accountId];
    this.accounts.forEach((a, i) => (a.sortIndex = i));
    return this.getState();
  }

  duplicateAccount(accountId: string): { state: AppStatePayload; newAccountId: string | null } {
    const orig = this.accounts.find((a) => a.id === accountId);
    if (!orig) return { state: this.getState(), newAccountId: null };
    const newId = crypto.randomUUID().toUpperCase();
    const copy: AgentAccount = {
      ...structuredClone(orig),
      id: newId,
      name: `${orig.name} Copy`,
      createdAt: new Date().toISOString(),
      sortIndex: this.accounts.length,
    };
    this.accounts.push(copy);
    if (this.snapshots[orig.id]) {
      this.snapshots[newId] = { ...structuredClone(this.snapshots[orig.id]), accountId: newId };
    }
    if (this.history[orig.id]) {
      this.history[newId] = structuredClone(this.history[orig.id]);
    }
    return { state: this.getState(), newAccountId: newId };
  }

  toggleAccountEnabled(accountId: string, enabled?: boolean): AppStatePayload {
    const acc = this.accounts.find((a) => a.id === accountId);
    if (acc) {
      acc.isEnabled = enabled ?? !acc.isEnabled;
    }
    return this.getState();
  }

  reorderAccounts(orderedIds: string[]): AppStatePayload {
    const byId = new Map(this.accounts.map((a) => [a.id, a]));
    const next: AgentAccount[] = [];
    for (const id of orderedIds) {
      const acc = byId.get(id);
      if (acc) {
        next.push(acc);
        byId.delete(id);
      }
    }
    for (const rem of byId.values()) next.push(rem);
    next.forEach((a, idx) => (a.sortIndex = idx));
    this.accounts = next;
    return this.getState();
  }

  updateManualUsage(accountId: string, updates: ManualWindowUpdate[]): AppStatePayload {
    const acc = this.accounts.find((a) => a.id === accountId);
    if (!acc) return this.getState();
    const nowIso = new Date().toISOString();
    for (const [idx, upd] of updates.entries()) {
      let mw = acc.manualWindows.find((w) => w.id === upd.id);
      if (!mw && acc.provider === 'museCode') {
        const isWeekly = idx > 0;
        mw = {
          id: upd.id,
          title: isWeekly ? 'Weekly' : '5-hour window',
          kind: isWeekly ? 'weekly' : 'fiveHour',
          periodSeconds: isWeekly ? 7 * 86_400 : 5 * 3600,
          anchor: upd.anchor,
          usedPercent: 0,
          usedUpdatedAt: '0001-01-01T00:00:00Z',
          followsCalendarMonth: false,
          scheduleIsPlaceholder: upd.scheduleIsPlaceholder,
        };
        acc.manualWindows.push(mw);
      }
      if (!mw) continue;
      mw.anchor = upd.anchor;
      mw.scheduleIsPlaceholder = upd.scheduleIsPlaceholder;
      if (upd.usedPercent != null) {
        mw.usedPercent = Math.max(0, Math.min(100, upd.usedPercent));
        mw.usedUpdatedAt = nowIso;
      }
    }
    this.snapshots[acc.id] = this.buildManualSnapshot(acc);
    return this.getState();
  }

  testConnection(account: AgentAccount): TestConnectionResult {
    const desc = getProviderDescriptor(account.provider);
    if (account.provider === 'geminiCLI') {
      return {
        ok: false,
        checkedAt: new Date().toISOString(),
        windows: [],
        errorMessage: 'Demo mode: sign-in expired.',
        signInHint: desc.signInHint,
      };
    }
    const existing = this.snapshots[account.id]?.windows ?? [
      {
        id: 'five_hour',
        kind: 'fiveHour',
        title: '5-hour window',
        usedFraction: 0.42,
        resetsAt: isoOffset(Date.now(), 7_800),
        duration: 5 * 3600,
        isDisabled: false,
        tokensLeftIsExact: false,
        reading: 'current',
      },
    ];
    return {
      ok: true,
      checkedAt: new Date().toISOString(),
      windows: structuredClone(existing),
      planName: this.snapshots[account.id]?.planName ?? 'Pro',
    };
  }

  scanAgents(): DetectionEntry[] {
    const detectedKinds = new Set([
      'claudeCode',
      'codex',
      'antigravity',
      'geminiApp',
      'geminiCLI',
      'grokBuild',
      'grokBot',
      'openCode',
      'gitHubCopilot',
    ]);
    const trackedKinds = new Set(this.accounts.map((a) => a.provider));
    const trackedTemplates = new Set(this.accounts.map((a) => a.settings?.templateID).filter(Boolean));

    const results: DetectionEntry[] = [];
    for (const p of PROVIDER_CATALOG) {
      if (p.kind === 'manual') continue;
      const isDetected = detectedKinds.has(p.kind);
      results.push({
        kind: p.kind,
        displayName: p.displayName,
        vendor: p.vendor,
        isDetected,
        summary: isDetected
          ? p.kind === 'gitHubCopilot'
            ? 'Signed in via gh CLI'
            : 'Detected on this machine'
          : 'Not found',
        alreadyTracked: trackedKinds.has(p.kind),
      });
    }
    for (const t of AGENT_TEMPLATES) {
      const isDetected = t.id === 'cursor' || t.id === 'windsurf';
      results.push({
        templateId: t.id,
        displayName: t.displayName,
        vendor: t.vendor,
        isDetected,
        summary: isDetected ? 'App detected on this machine' : 'Not found',
        alreadyTracked: trackedTemplates.has(t.id),
      });
    }
    return results;
  }

  getHistory(accountId: string): HistoryPoint[] {
    return structuredClone(this.history[accountId] ?? []);
  }

  getDiagnostics(accountId: string): string {
    const acc = this.accounts.find((a) => a.id === accountId);
    if (!acc) return 'Agent not found.\n';
    return buildDiagnosticsText(acc, this.snapshots[accountId], '1.0.0 (Demo)', new Date());
  }

  saveSettings(settings: AppSettings): AppStatePayload {
    this.settings = structuredClone(settings);
    return this.getState();
  }

  resetSettings(): AppStatePayload {
    this.settings = createDefaultSettings();
    return this.getState();
  }

  exportBackup(): string {
    return JSON.stringify(
      {
        version: 1,
        exportedAt: new Date().toISOString(),
        accounts: this.accounts,
        settings: this.settings,
      },
      null,
      2
    );
  }

  importBackup(jsonText: string): AppStatePayload {
    const parsed = JSON.parse(jsonText) as {
      accounts?: AgentAccount[];
      settings?: Partial<AppSettings>;
    };
    if (Array.isArray(parsed.accounts)) {
      this.accounts = parsed.accounts;
    }
    if (parsed.settings) {
      this.settings = { ...createDefaultSettings(), ...parsed.settings };
    }
    return this.getState();
  }

  exportHistoryCsv(): string {
    const rows = ['account_id,account_name,window_id,timestamp,used_fraction,resets_at'];
    for (const acc of this.accounts) {
      for (const pt of this.history[acc.id] ?? []) {
        rows.push(
          `"${acc.id}","${acc.name.replace(/"/g, '""')}","${pt.windowId}","${pt.timestamp}",${pt.usedFraction.toFixed(4)},"${pt.resetsAt ?? ''}"`
        );
      }
    }
    return rows.join('\n') + '\n';
  }

  clearHistory(): AppStatePayload {
    for (const key of Object.keys(this.history)) {
      this.history[key] = [];
    }
    return this.getState();
  }

  getAIRewireStatus(): AIRewireStatus {
    return structuredClone(this.aiRewire);
  }

  runAIRewireAction(req: AIRewireActionRequest): AIRewireStatus {
    const enc = new TextEncoder();
    switch (req.action) {
      case 'rebuild':
        this.aiRewire.lastRebuiltAt = new Date().toISOString();
        this.aiRewire.statusText = `Brain rebuilt just now · ${this.aiRewire.sessionCount.toLocaleString()} sessions indexed.`;
        break;
      case 'saveProfile':
        this.aiRewire.profile = req.content;
        this.aiRewire.profileBytes = enc.encode(req.content).length;
        this.aiRewire.statusText = 'Shared profile saved.';
        break;
      case 'saveOperatingMemory':
        this.aiRewire.operatingMemory = req.content;
        this.aiRewire.operatingMemoryBytes = enc.encode(req.content).length;
        this.aiRewire.statusText = 'Operating memory saved.';
        break;
      case 'lockSkill': {
        const s = this.aiRewire.skills.find((x) => x.name === req.name);
        if (s) s.locked = true;
        this.aiRewire.statusText = `Locked ${req.name}.`;
        break;
      }
      case 'unlockSkill': {
        const s = this.aiRewire.skills.find((x) => x.name === req.name);
        if (s) s.locked = false;
        this.aiRewire.statusText = `Unlocked ${req.name}.`;
        break;
      }
      case 'removeSkill':
        this.aiRewire.skills = this.aiRewire.skills.filter((x) => x.name !== req.name || x.locked);
        this.aiRewire.statusText = `Removed ${req.name}.`;
        break;
    }
    return this.getAIRewireStatus();
  }
}
