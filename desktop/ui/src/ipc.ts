import { invoke } from '@tauri-apps/api/core';
import { listen, type UnlistenFn } from '@tauri-apps/api/event';
import { createDefaultSettings, DemoBackend } from './demo';
import { hexToRgb, mixHex } from './theme';
import type {
  AgentAccount,
  AIRewireActionRequest,
  AIRewireStatus,
  AppSettings,
  AppStatePayload,
  DetectionEntry,
  HistoryPoint,
  ManualWindowUpdate,
  OmarchyTheme,
  SnapshotStatus,
  TestConnectionResult,
  UsageSnapshot,
} from './types';

declare global {
  interface Window {
    __TAURI_INTERNALS__?: unknown;
  }
}

export function isTauriRuntime(): boolean {
  return typeof window !== 'undefined' && typeof window.__TAURI_INTERNALS__ !== 'undefined';
}

/** Normalize Rust / Swift SnapshotStatus JSON variants into canonical { kind, message } */
export function normalizeStatus(raw: unknown): SnapshotStatus {
  if (!raw) return { kind: 'ok' };
  if (typeof raw === 'string') {
    if (raw === 'ok') return { kind: 'ok' };
    return { kind: 'failed', message: raw };
  }
  if (typeof raw === 'object') {
    const obj = raw as Record<string, unknown>;
    if (typeof obj.kind === 'string') {
      return {
        kind: obj.kind as SnapshotStatus['kind'],
        message: typeof obj.message === 'string' ? obj.message : null,
      };
    }
    if ('ok' in obj) return { kind: 'ok' };
    const extract = (v: unknown): string => {
      if (typeof v === 'string') return v;
      if (v && typeof v === 'object' && typeof (v as Record<string, unknown>)._0 === 'string') {
        return (v as Record<string, unknown>)._0 as string;
      }
      return '';
    };
    if ('needsAuthentication' in obj) {
      return { kind: 'needsAuthentication', message: extract(obj.needsAuthentication) };
    }
    if ('unavailable' in obj) {
      return { kind: 'unavailable', message: extract(obj.unavailable) };
    }
    if ('failed' in obj) {
      return { kind: 'failed', message: extract(obj.failed) };
    }
  }
  return { kind: 'ok' };
}

function normalizeSnapshot(raw: Record<string, unknown>, fallbackId?: string): UsageSnapshot {
  const accountId = String(raw.accountId ?? raw.accountID ?? fallbackId ?? '');
  return {
    accountId,
    fetchedAt: String(raw.fetchedAt ?? new Date().toISOString()),
    lastSuccessAt: (raw.lastSuccessAt as string | null) ?? null,
    dataAsOf: (raw.dataAsOf as string | null) ?? null,
    status: normalizeStatus(raw.status),
    source: (raw.source as UsageSnapshot['source']) ?? 'liveAPI',
    planName: (raw.planName as string | null) ?? null,
    accountLabel: (raw.accountLabel as string | null) ?? null,
    windows: Array.isArray(raw.windows) ? (raw.windows as UsageSnapshot['windows']) : [],
    facts: Array.isArray(raw.facts) ? (raw.facts as UsageSnapshot['facts']) : [],
  };
}

function normalizeSettings(raw: Record<string, unknown> | undefined): AppSettings {
  const d = createDefaultSettings();
  if (!raw) return d;
  return {
    refreshIntervalSeconds: Number(raw.refreshIntervalSeconds ?? d.refreshIntervalSeconds),
    displayMode: (raw.displayMode as AppSettings['displayMode']) ?? d.displayMode,
    appearance: (raw.appearance as AppSettings['appearance']) ?? d.appearance,
    clockFormat: (raw.clockFormat as AppSettings['clockFormat']) ?? d.clockFormat,
    menuBarStyle:
      (raw.menuBarStyle as AppSettings['menuBarStyle']) ??
      (raw.trayMode as AppSettings['menuBarStyle']) ??
      d.menuBarStyle,
    menuBarAccountId:
      (raw.menuBarAccountId as string | null) ??
      (raw.menuBarAccountID as string | null) ??
      null,
    notificationsEnabled: Boolean(raw.notificationsEnabled ?? d.notificationsEnabled),
    warningThresholds: Array.isArray(raw.warningThresholds)
      ? (raw.warningThresholds as number[])
      : d.warningThresholds,
    notifyOnReset: Boolean(raw.notifyOnReset ?? d.notifyOnReset),
    notifyOnPace: Boolean(raw.notifyOnPace ?? d.notifyOnPace),
    showTrayBadge: Boolean(raw.showTrayBadge ?? raw.showDockBadge ?? d.showTrayBadge),
    hideAccountLabels: Boolean(raw.hideAccountLabels ?? d.hideAccountLabels),
    launchAtLogin: Boolean(raw.launchAtLogin ?? d.launchAtLogin),
    hasCompletedOnboarding: Boolean(raw.hasCompletedOnboarding ?? d.hasCompletedOnboarding),
  };
}

function strField(o: Record<string, unknown>, ...keys: string[]): string | undefined {
  for (const k of keys) {
    const v = o[k];
    if (typeof v === 'string' && v.trim()) return v.trim();
  }
  return undefined;
}

export function normalizeOmarchyTheme(raw: unknown): OmarchyTheme | null {
  if (!raw || typeof raw !== 'object') return null;
  const o = raw as Record<string, unknown>;

  const isLight =
    typeof o.isLight === 'boolean'
      ? o.isLight
      : typeof o.is_light === 'boolean'
        ? o.is_light
        : typeof o.isDark === 'boolean'
          ? !o.isDark
          : typeof o.is_dark === 'boolean'
            ? !o.is_dark
            : false;

  const bgCanvas =
    strField(o, 'bgCanvas', 'bg_canvas', 'backgroundHex', 'background_hex', 'background') ??
    '#1a1b26';
  const bgCard =
    strField(o, 'bgCard', 'bg_card', 'surfaceHex', 'surface_hex', 'card') ??
    mixHex(bgCanvas, isLight ? '#000000' : '#FFFFFF', isLight ? 0.03 : 0.06);
  const bgSidebar =
    strField(o, 'bgSidebar', 'bg_sidebar', 'sidebar') ??
    mixHex(bgCanvas, '#000000', isLight ? 0.04 : 0.14);
  const bgElevated =
    strField(o, 'bgElevated', 'bg_elevated', 'elevated') ??
    mixHex(bgCard, isLight ? '#000000' : '#FFFFFF', isLight ? 0.05 : 0.08);
  const textPrimary =
    strField(o, 'textPrimary', 'text_primary', 'foregroundHex', 'foreground_hex', 'foreground') ??
    (isLight ? '#1d1d1f' : '#f5f5f7');
  const textSecondary =
    strField(o, 'textSecondary', 'text_secondary', 'mutedHex', 'muted_hex', 'muted') ??
    (isLight ? '#6e6e73' : '#9ca3af');
  const accent =
    strField(o, 'accentHex', 'accent_hex', 'accent', 'color4') ?? '#7aa2f7';

  let borderHairline = strField(o, 'borderHairline', 'border_hairline');
  if (!borderHairline) {
    const borderHex = strField(o, 'borderHex', 'border_hex', 'border');
    const rgb = borderHex ? hexToRgb(borderHex) : hexToRgb(textPrimary);
    borderHairline = rgb
      ? `rgba(${rgb.r}, ${rgb.g}, ${rgb.b}, ${isLight ? '0.14' : '0.16'})`
      : isLight
        ? 'rgba(0,0,0,0.09)'
        : 'rgba(255,255,255,0.10)';
  }

  return {
    name: strField(o, 'name', 'themeName', 'theme_name') ?? 'Omarchy',
    isLight,
    bgCanvas,
    bgSidebar,
    bgCard,
    bgElevated,
    borderHairline,
    textPrimary,
    textSecondary,
    accent,
  };
}

export function normalizeStatePayload(raw: Record<string, unknown>): AppStatePayload {
  const accounts = Array.isArray(raw.accounts) ? (raw.accounts as AgentAccount[]) : [];
  const rawSnaps = (raw.snapshots ?? {}) as Record<string, Record<string, unknown>>;
  const snapshots: Record<string, UsageSnapshot> = {};
  for (const [key, val] of Object.entries(rawSnaps)) {
    if (val && typeof val === 'object') {
      const snap = normalizeSnapshot(val, key);
      snapshots[snap.accountId || key] = snap;
    }
  }
  const settings = normalizeSettings(raw.settings as Record<string, unknown> | undefined);
  const omarchyTheme = normalizeOmarchyTheme(raw.omarchyTheme ?? raw.omarchy_theme);
  const rawPlat = (raw.platform ?? {}) as Record<string, unknown>;
  const isDemo = Boolean(raw.isDemo ?? raw.is_demo ?? false);

  return {
    accounts,
    snapshots,
    settings,
    storageWarning: (raw.storageWarning ?? raw.storage_warning ?? null) as string | null,
    omarchyTheme,
    isDemo,
    platform: {
      os: (rawPlat.os as AppStatePayload['platform']['os']) ?? 'linux',
      label: String(rawPlat.label ?? 'Desktop'),
      desktop: (rawPlat.desktop as string | null) ?? null,
      version: String(rawPlat.version ?? '1.0.0'),
      isDemo,
      dataDir: (rawPlat.dataDir ?? rawPlat.data_dir ?? null) as string | null,
    },
  };
}

function serializeSettingsForRust(s: AppSettings): Record<string, unknown> {
  return {
    refreshIntervalSeconds: s.refreshIntervalSeconds,
    displayMode: s.displayMode,
    appearance: s.appearance,
    clockFormat: s.clockFormat,
    menuBarStyle: s.menuBarStyle,
    menuBarAccountID: s.menuBarAccountId ?? null,
    menuBarAccountId: s.menuBarAccountId ?? null,
    notificationsEnabled: s.notificationsEnabled,
    warningThresholds: s.warningThresholds,
    notifyOnReset: s.notifyOnReset,
    notifyOnPace: s.notifyOnPace,
    showDockBadge: s.showTrayBadge,
    showTrayBadge: s.showTrayBadge,
    hideAccountLabels: s.hideAccountLabels,
    showDockIcon: true,
    launchAtLogin: s.launchAtLogin,
    hasCompletedOnboarding: s.hasCompletedOnboarding,
  };
}

function normalizeHistory(raw: unknown): HistoryPoint[] {
  if (!Array.isArray(raw)) return [];
  return raw.map((item) => {
    const o = item as Record<string, unknown>;
    return {
      windowId: String(o.windowId ?? o.windowID ?? ''),
      timestamp: String(o.timestamp ?? ''),
      usedFraction: Number(o.usedFraction ?? 0),
      resetsAt: (o.resetsAt as string | null) ?? null,
    };
  });
}

export class CupoIpc {
  readonly demo = new DemoBackend();

  private get useTauri(): boolean {
    return isTauriRuntime();
  }

  async getState(): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.getState();
    const raw = await invoke<Record<string, unknown>>('get_state');
    return normalizeStatePayload(raw);
  }

  async refreshAll(): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.refreshAll();
    const raw = await invoke<Record<string, unknown>>('refresh_all');
    return normalizeStatePayload(raw);
  }

  async refreshAccount(accountId: string): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.refreshAccount(accountId);
    const raw = await invoke<Record<string, unknown>>('refresh_account', { accountId });
    return normalizeStatePayload(raw);
  }

  async saveAccount(account: AgentAccount): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.saveAccount(account);
    const raw = await invoke<Record<string, unknown>>('save_account', { account });
    return normalizeStatePayload(raw);
  }

  async deleteAccount(accountId: string): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.deleteAccount(accountId);
    const raw = await invoke<Record<string, unknown>>('delete_account', { accountId });
    return normalizeStatePayload(raw);
  }

  async duplicateAccount(
    accountId: string
  ): Promise<{ state: AppStatePayload; newAccountId: string | null }> {
    if (!this.useTauri) return this.demo.duplicateAccount(accountId);
    const raw = await invoke<Record<string, unknown>>('duplicate_account', { accountId });
    if (raw.state && typeof raw.state === 'object') {
      return {
        state: normalizeStatePayload(raw.state as Record<string, unknown>),
        newAccountId: (raw.newAccountId ?? raw.new_account_id ?? null) as string | null,
      };
    }
    return { state: normalizeStatePayload(raw), newAccountId: null };
  }

  async toggleAccountEnabled(accountId: string, enabled?: boolean): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.toggleAccountEnabled(accountId, enabled);
    const raw = await invoke<Record<string, unknown>>('toggle_account_enabled', {
      accountId,
      enabled,
    });
    return normalizeStatePayload(raw);
  }

  async reorderAccounts(orderedIds: string[]): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.reorderAccounts(orderedIds);
    const raw = await invoke<Record<string, unknown>>('reorder_accounts', { orderedIds });
    return normalizeStatePayload(raw);
  }

  async updateManualUsage(
    accountId: string,
    updates: ManualWindowUpdate[]
  ): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.updateManualUsage(accountId, updates);
    const raw = await invoke<Record<string, unknown>>('update_manual_usage', {
      accountId,
      updates,
    });
    return normalizeStatePayload(raw);
  }

  async testConnection(account: AgentAccount): Promise<TestConnectionResult> {
    if (!this.useTauri) return this.demo.testConnection(account);
    return invoke<TestConnectionResult>('test_connection', { account });
  }

  async scanAgents(): Promise<DetectionEntry[]> {
    if (!this.useTauri) return this.demo.scanAgents();
    return invoke<DetectionEntry[]>('scan_agents');
  }

  async getHistory(accountId: string): Promise<HistoryPoint[]> {
    if (!this.useTauri) return this.demo.getHistory(accountId);
    const raw = await invoke<unknown>('get_history', { accountId });
    return normalizeHistory(raw);
  }

  async getDiagnostics(accountId: string): Promise<string> {
    if (!this.useTauri) return this.demo.getDiagnostics(accountId);
    return invoke<string>('get_diagnostics', { accountId });
  }

  async saveSettings(settings: AppSettings): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.saveSettings(settings);
    const raw = await invoke<Record<string, unknown>>('save_settings', {
      settings: serializeSettingsForRust(settings),
    });
    return normalizeStatePayload(raw);
  }

  async resetSettings(): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.resetSettings();
    const raw = await invoke<Record<string, unknown>>('reset_settings');
    return normalizeStatePayload(raw);
  }

  async exportBackup(): Promise<string> {
    if (!this.useTauri) return this.demo.exportBackup();
    return invoke<string>('export_backup');
  }

  async importBackup(jsonText: string): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.importBackup(jsonText);
    const raw = await invoke<Record<string, unknown>>('import_backup', { json: jsonText });
    return normalizeStatePayload(raw);
  }

  async exportHistoryCsv(): Promise<string> {
    if (!this.useTauri) return this.demo.exportHistoryCsv();
    return invoke<string>('export_history_csv');
  }

  async clearHistory(): Promise<AppStatePayload> {
    if (!this.useTauri) return this.demo.clearHistory();
    const raw = await invoke<Record<string, unknown>>('clear_history');
    return normalizeStatePayload(raw);
  }

  async sendTestNotification(): Promise<void> {
    if (!this.useTauri) return;
    await invoke<void>('send_test_notification');
  }

  async openDataFolder(): Promise<void> {
    if (!this.useTauri) return;
    await invoke<void>('open_data_folder');
  }

  async openExternalUrl(url: string): Promise<void> {
    if (!this.useTauri) {
      window.open(url, '_blank', 'noopener,noreferrer');
      return;
    }
    await invoke<void>('open_external_url', { url });
  }

  async openMainWindow(accountId?: string | null, openSettings = false): Promise<void> {
    if (!this.useTauri) {
      const targetUrl = new URL(window.location.href);
      targetUrl.searchParams.delete('view');
      if (accountId) targetUrl.searchParams.set('agent', accountId);
      if (openSettings) targetUrl.searchParams.set('settings', '1');
      window.location.href = targetUrl.toString();
      return;
    }
    await invoke<void>('open_main_window', { accountId: accountId ?? null, openSettings });
  }

  async quitApp(): Promise<void> {
    if (!this.useTauri) return;
    await invoke<void>('quit_app');
  }

  async getAiRewireStatus(): Promise<AIRewireStatus> {
    if (!this.useTauri) return this.demo.getAIRewireStatus();
    return invoke<AIRewireStatus>('get_ai_rewire_status');
  }

  async runAiRewire(): Promise<AIRewireStatus> {
    if (!this.useTauri) return this.demo.runAIRewireAction({ action: 'rebuild' });
    return invoke<AIRewireStatus>('run_ai_rewire');
  }

  async aiRewireStatus(): Promise<AIRewireStatus> {
    return this.getAiRewireStatus();
  }

  async aiRewireAction(req: AIRewireActionRequest): Promise<AIRewireStatus> {
    if (!this.useTauri) return this.demo.runAIRewireAction(req);
    return invoke<AIRewireStatus>('ai_rewire_action', { request: req });
  }

  async listenEvents(handlers: {
    onStateUpdated: (state: AppStatePayload) => void;
    onOmarchyThemeChanged: (theme: OmarchyTheme) => void;
    onNavigate?: (target: { accountId?: string | null; openSettings?: boolean }) => void;
    onAiRewireUpdated?: (status: AIRewireStatus) => void;
  }): Promise<() => void> {
    if (!this.useTauri) return () => {};
    const unlisteners: UnlistenFn[] = [];
    unlisteners.push(
      await listen<Record<string, unknown>>('cupo://state-updated', (ev) => {
        if (ev.payload && typeof ev.payload === 'object') {
          handlers.onStateUpdated(normalizeStatePayload(ev.payload));
        }
      })
    );
    unlisteners.push(
      await listen<unknown>('cupo://omarchy-theme-changed', (ev) => {
        const theme = normalizeOmarchyTheme(ev.payload);
        if (theme) handlers.onOmarchyThemeChanged(theme);
      })
    );
    if (handlers.onNavigate) {
      const onNav = handlers.onNavigate;
      unlisteners.push(
        await listen<{ accountId?: string | null; openSettings?: boolean }>('cupo://navigate', (ev) => {
          if (ev.payload && typeof ev.payload === 'object') {
            onNav(ev.payload);
          }
        })
      );
    }
    if (handlers.onAiRewireUpdated) {
      const onRewire = handlers.onAiRewireUpdated;
      unlisteners.push(
        await listen<AIRewireStatus>('cupo://ai-rewire-updated', (ev) => {
          if (ev.payload && typeof ev.payload === 'object') {
            onRewire(ev.payload);
          }
        })
      );
    }
    return () => {
      for (const un of unlisteners) un();
    };
  }
}

export const ipc = new CupoIpc();
