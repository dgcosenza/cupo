export type ProviderKind =
  | 'claudeCode'
  | 'codex'
  | 'antigravity'
  | 'geminiApp'
  | 'geminiCLI'
  | 'grokBuild'
  | 'grokBot'
  | 'openCode'
  | 'gitHubCopilot'
  | 'museCode'
  | 'openRouter'
  | 'deepSeek'
  | 'moonshot'
  | 'siliconFlow'
  | 'synthetic'
  | 'deepInfra'
  | 'stepFun'
  | 'resembleAI'
  | 'vercelAIGateway'
  | 'zai'
  | 'hyperbolic'
  | 'xaiPrepaidBalance'
  | 'novita'
  | 'anthropicCostReport'
  | 'cartesia'
  | 'deepgram'
  | 'deeplFree'
  | 'deeplPro'
  | 'deepseekAccount'
  | 'elevenLabs'
  | 'featherlessCredits'
  | 'linkup'
  | 'mistralSpendLimit'
  | 'moonshotCN'
  | 'moonshotInternational'
  | 'openRouterCredits'
  | 'openRouterKey'
  | 'poe'
  | 'requesty'
  | 'revAI'
  | 'siliconFlowAccount'
  | 'tavily'
  | 'venice'
  | 'zhipuBigModel'
  | 'manual';

export type WindowKind = 'fiveHour' | 'daily' | 'weekly' | 'monthly' | 'custom';

export type ReadingState = 'current' | 'missing' | 'outdated';

export type SnapshotSource = 'liveAPI' | 'cliBridge' | 'localCache' | 'manual' | 'demo';

export type SnapshotStatusKind = 'ok' | 'needsAuthentication' | 'unavailable' | 'failed';

export interface SnapshotStatus {
  kind: SnapshotStatusKind;
  message?: string | null;
}

export interface TokenTally {
  input: number;
  output: number;
  cacheRead: number;
  cacheWrite: number;
}

export interface QuotaWindow {
  id: string;
  kind: WindowKind;
  title: string;
  group?: string | null;
  usedFraction: number;
  resetsAt?: string | null; // ISO-8601
  duration?: number | null; // seconds
  isDisabled: boolean;
  tokensUsed?: number | null;
  tokenBreakdown?: TokenTally | null;
  estimatedTokensLeft?: number | null;
  tokensLeftIsExact: boolean;
  reading: ReadingState;
  note?: string | null;
}

export interface UsageFact {
  label: string;
  value: string;
}

export interface ManualWindow {
  id: string;
  title: string;
  kind: WindowKind;
  periodSeconds: number;
  anchor: string; // ISO-8601
  usedPercent: number;
  usedUpdatedAt: string; // ISO-8601; distant past if never entered
  followsCalendarMonth: boolean;
  scheduleIsPlaceholder: boolean;
}

export interface AgentAccount {
  id: string;
  name: string;
  provider: ProviderKind;
  symbolName?: string | null;
  tintHex?: string | null;
  isEnabled: boolean;
  notes: string;
  settings: Record<string, string>;
  manualWindows: ManualWindow[];
  createdAt: string;
  sortIndex: number;
}

export interface UsageSnapshot {
  accountId: string;
  fetchedAt: string;
  lastSuccessAt?: string | null;
  dataAsOf?: string | null;
  status: SnapshotStatus;
  source: SnapshotSource;
  planName?: string | null;
  accountLabel?: string | null;
  windows: QuotaWindow[];
  facts: UsageFact[];
}

export interface HistoryPoint {
  windowId: string;
  timestamp: string;
  usedFraction: number;
  resetsAt?: string | null;
}

export type UsageDisplayMode = 'remaining' | 'used';
export type AppAppearance = 'system' | 'light' | 'dark' | 'omarchy';
export type ClockFormat = 'system' | 'twelveHour' | 'twentyFourHour';
export type MenuBarStyle = 'iconOnly' | 'mostConstrained' | 'pinnedAccount';

export interface AppSettings {
  refreshIntervalSeconds: number;
  displayMode: UsageDisplayMode;
  appearance: AppAppearance;
  clockFormat: ClockFormat;
  menuBarStyle: MenuBarStyle;
  menuBarAccountId?: string | null;
  notificationsEnabled: boolean;
  warningThresholds: number[];
  notifyOnReset: boolean;
  notifyOnPace: boolean;
  showTrayBadge: boolean;
  hideAccountLabels: boolean;
  launchAtLogin: boolean;
  hasCompletedOnboarding: boolean;
}

export interface OmarchyTheme {
  name: string;
  isLight?: boolean;
  bgCanvas: string;
  bgSidebar: string;
  bgCard: string;
  bgElevated: string;
  borderHairline: string;
  textPrimary: string;
  textSecondary: string;
  accent: string;
}

export interface DetectionEntry {
  kind?: ProviderKind;
  templateId?: string;
  displayName: string;
  vendor: string;
  isDetected: boolean;
  summary: string;
  alreadyTracked?: boolean;
}

export interface TestConnectionResult {
  ok: boolean;
  checkedAt: string;
  windows: QuotaWindow[];
  planName?: string | null;
  errorMessage?: string | null;
  signInHint?: string | null;
}

export interface AIRewireSkill {
  name: string;
  locked: boolean;
  sizeBytes?: number;
}

export interface AIRewireStatus {
  available: boolean;
  running: boolean;
  sessionCount: number;
  memoryFileCount: number;
  lastRebuiltAt?: string | null;
  profile: string;
  profileBytes: number;
  profileCapBytes: number;
  operatingMemory: string;
  operatingMemoryBytes: number;
  operatingMemoryCapBytes: number;
  skills: AIRewireSkill[];
  statusText: string;
}

export type AIRewireActionRequest =
  | { action: 'rebuild' }
  | { action: 'saveProfile'; content: string }
  | { action: 'saveOperatingMemory'; content: string }
  | { action: 'lockSkill'; name: string }
  | { action: 'unlockSkill'; name: string }
  | { action: 'removeSkill'; name: string };

export interface PlatformInfo {
  os: 'linux' | 'freebsd' | 'windows' | 'macos' | 'web';
  label: string;
  desktop?: string | null;
  version: string;
  isDemo: boolean;
  dataDir?: string | null;
}

export interface AppStatePayload {
  accounts: AgentAccount[];
  snapshots: Record<string, UsageSnapshot>;
  settings: AppSettings;
  storageWarning?: string | null;
  omarchyTheme?: OmarchyTheme | null;
  platform: PlatformInfo;
  isDemo: boolean;
}

export type Severity = 'normal' | 'elevated' | 'warning' | 'critical' | 'exhausted';

export type ForecastOutlook =
  | 'notEnoughData'
  | 'idle'
  | 'onTrack'
  | 'tight'
  | 'willRunOut'
  | 'exhausted';

export interface Forecast {
  outlook: ForecastOutlook;
  burnPerHour: number | null;
  projectedUsedAtReset: number | null;
  runsOutAt: Date | null;
  elapsedFraction: number | null;
  notStarted: boolean;
}

export interface ProviderSettingField {
  key: string;
  label: string;
  placeholder: string;
  help: string;
}

export interface ProviderDescriptor {
  kind: ProviderKind;
  displayName: string;
  vendor: string;
  summary: string;
  windowSummary: string;
  fallbackSymbol: string;
  mark?: 'xAI' | 'metaMuse';
  tintHex: string;
  dataSourceNote: string;
  signInHint: string;
  usagePageUrl?: string;
  settingsFields: ProviderSettingField[];
  windowsNote: string;
  isManuallyTracked: boolean;
  definitionId?: string;
}

export interface TemplateWindowSpec {
  title: string;
  kind: WindowKind;
  periodSeconds: number;
  followsCalendarMonth?: boolean;
}

export interface AgentTemplate {
  id: string;
  displayName: string;
  vendor: string;
  summary: string;
  fallbackSymbol: string;
  tintHex: string;
  windows: TemplateWindowSpec[];
  planNote: string;
  usagePageUrl?: string;
}

export type ManualWindowUpdate = {
  id: string;
  usedPercent: number | null;
  anchor: string;
  scheduleIsPlaceholder: boolean;
};
