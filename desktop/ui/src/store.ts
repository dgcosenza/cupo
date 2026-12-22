import { createDefaultSettings } from './demo';
import { filterAccounts } from './format';
import { ipc } from './ipc';
import { applyTheme, OMARCHY_PRESETS } from './theme';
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
  PlatformInfo,
  UsageSnapshot,
} from './types';

export type Selection = { kind: 'overview' } | { kind: 'agent'; id: string };

export type SettingsTabId = 'general' | 'tray' | 'notifications' | 'privacy' | 'about';

export type ActiveModal =
  | null
  | { kind: 'addAgent' }
  | { kind: 'editAgent'; accountId: string }
  | { kind: 'updateUsage'; accountId: string }
  | { kind: 'settings'; tab: SettingsTabId }
  | { kind: 'scanAgents' }
  | { kind: 'attention' }
  | { kind: 'confirmDelete'; accountId: string };

export interface ContextMenuState {
  accountId: string;
  x: number;
  y: number;
}

export interface ToastMessage {
  id: number;
  text: string;
  tone: 'info' | 'success' | 'warning';
}

export interface UIState {
  accounts: AgentAccount[];
  snapshots: Record<string, UsageSnapshot>;
  historyCache: Record<string, HistoryPoint[]>;
  settings: AppSettings;
  storageWarning: string | null;
  dismissedStorageWarning: string | null;
  omarchyTheme: OmarchyTheme | null;
  platform: PlatformInfo;
  isDemo: boolean;
  selection: Selection;
  searchQuery: string;
  modal: ActiveModal;
  contextMenu: ContextMenuState | null;
  moreMenuOpen: boolean;
  refreshingIds: Set<string>;
  refreshingAll: boolean;
  detections: DetectionEntry[] | null;
  aiRewire: AIRewireStatus | null;
  toast: ToastMessage | null;
  now: Date;
}

type Listener = () => void;

export class CupoStore {
  state: UIState = {
    accounts: [],
    snapshots: {},
    historyCache: {},
    settings: createDefaultSettings(),
    storageWarning: null,
    dismissedStorageWarning: null,
    omarchyTheme: null,
    platform: {
      os: 'linux',
      label: 'Linux',
      version: '1.0.0',
      isDemo: true,
    },
    isDemo: true,
    selection: { kind: 'overview' },
    searchQuery: '',
    modal: null,
    contextMenu: null,
    moreMenuOpen: false,
    refreshingIds: new Set<string>(),
    refreshingAll: false,
    detections: null,
    aiRewire: null,
    toast: null,
    now: new Date(),
  };

  private listeners = new Set<Listener>();
  private toastSeq = 0;
  private toastTimer: ReturnType<typeof setTimeout> | null = null;

  subscribe(fn: Listener): () => void {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  }

  emit() {
    for (const fn of this.listeners) fn();
  }

  applyPayload(payload: AppStatePayload) {
    const prevWarning = this.state.storageWarning;
    this.state.accounts = [...payload.accounts].sort((a, b) => a.sortIndex - b.sortIndex);
    this.state.snapshots = payload.snapshots;
    this.state.settings = payload.settings;
    this.state.storageWarning = payload.storageWarning ?? null;
    if (this.state.storageWarning !== prevWarning) {
      this.state.dismissedStorageWarning = null;
    }
    this.state.omarchyTheme = payload.omarchyTheme ?? this.state.omarchyTheme;
    this.state.platform = payload.platform;
    this.state.isDemo = payload.isDemo;
    this.state.now = new Date();

    if (this.state.selection.kind === 'agent') {
      const selectedId = this.state.selection.id;
      if (!this.state.accounts.some((a) => a.id === selectedId)) {
        // keep missing agent selection or fall back cleanly on delete
      }
    }

    applyTheme(this.state.settings.appearance, this.state.omarchyTheme);
    this.emit();
  }

  async init() {
    const payload = await ipc.getState();
    this.applyPayload(payload);

    // Preload history for all accounts in background so forecasts on overview cards are instant
    await Promise.all(
      this.state.accounts.map(async (acc) => {
        try {
          this.state.historyCache[acc.id] = await ipc.getHistory(acc.id);
        } catch {
          // ignore
        }
      })
    );
    this.emit();

    // Preload AI-Rewire status so toolbar & popover button immediately reflect live status
    void this.loadAIRewire();

    await ipc.listenEvents({
      onStateUpdated: (next) => {
        this.applyPayload(next);
        if (this.state.selection.kind === 'agent') {
          void this.loadHistory(this.state.selection.id);
        }
      },
      onOmarchyThemeChanged: (theme) => {
        this.state.omarchyTheme = theme;
        applyTheme(this.state.settings.appearance, theme);
        this.emit();
      },
      onNavigate: (target) => {
        if (target.accountId && this.state.accounts.some((a) => a.id === target.accountId)) {
          this.selectAgent(target.accountId);
        }
        if (target.openSettings) {
          this.openModal({ kind: 'settings', tab: 'general' });
        }
      },
      onAiRewireUpdated: (status) => {
        this.state.aiRewire = status;
        this.emit();
      },
    });
  }

  async loadHistory(accountId: string) {
    try {
      this.state.historyCache[accountId] = await ipc.getHistory(accountId);
      this.emit();
    } catch {
      // ignore
    }
  }

  selectOverview() {
    this.state.selection = { kind: 'overview' };
    this.state.moreMenuOpen = false;
    this.state.contextMenu = null;
    this.emit();
  }

  selectAgent(id: string) {
    this.state.selection = { kind: 'agent', id };
    this.state.moreMenuOpen = false;
    this.state.contextMenu = null;
    this.emit();
    void this.loadHistory(id);
  }

  stepAgent(delta: 1 | -1) {
    if (this.state.modal) return;
    const visible = filterAccounts(this.state.accounts, this.state.searchQuery);
    if (visible.length === 0) return;
    if (this.state.selection.kind === 'overview') {
      const target = delta > 0 ? visible[0] : visible[visible.length - 1];
      this.selectAgent(target.id);
      return;
    }
    const currentId = this.state.selection.id;
    const idx = visible.findIndex((a) => a.id === currentId);
    if (idx < 0) {
      this.selectAgent(visible[0].id);
      return;
    }
    const nextIdx = (idx + delta + visible.length) % visible.length;
    this.selectAgent(visible[nextIdx].id);
  }

  setSearchQuery(query: string) {
    this.state.searchQuery = query;
    this.emit();
  }

  openModal(modal: ActiveModal) {
    this.state.modal = modal;
    this.state.contextMenu = null;
    this.state.moreMenuOpen = false;
    this.emit();
    if (modal?.kind === 'addAgent' || modal?.kind === 'scanAgents') {
      void this.scanAgents();
    }
    if (modal?.kind === 'settings') {
      void this.loadAIRewire();
    }
  }

  closeModal() {
    this.state.modal = null;
    this.emit();
  }

  openContextMenu(accountId: string, x: number, y: number) {
    this.state.contextMenu = { accountId, x, y };
    this.state.moreMenuOpen = false;
    this.emit();
  }

  closeMenus() {
    if (!this.state.contextMenu && !this.state.moreMenuOpen) return;
    this.state.contextMenu = null;
    this.state.moreMenuOpen = false;
    this.emit();
  }

  toggleMoreMenu() {
    this.state.moreMenuOpen = !this.state.moreMenuOpen;
    this.state.contextMenu = null;
    this.emit();
  }

  dismissStorageWarning() {
    this.state.dismissedStorageWarning = this.state.storageWarning;
    this.emit();
  }

  showToast(text: string, tone: ToastMessage['tone'] = 'info') {
    this.toastSeq += 1;
    this.state.toast = { id: this.toastSeq, text, tone };
    if (this.toastTimer) clearTimeout(this.toastTimer);
    this.toastTimer = setTimeout(() => {
      this.state.toast = null;
      this.emit();
    }, 3200);
    this.emit();
  }

  tickNow() {
    this.state.now = new Date();
    this.emit();
  }

  async refreshAll() {
    if (this.state.refreshingAll || !this.state.accounts.some((a) => a.isEnabled)) return;
    this.state.refreshingAll = true;
    this.emit();
    try {
      const next = await ipc.refreshAll();
      this.applyPayload(next);
      if (this.state.selection.kind === 'agent') {
        await this.loadHistory(this.state.selection.id);
      }
    } finally {
      this.state.refreshingAll = false;
      this.emit();
    }
  }

  async refreshAccount(accountId: string) {
    const acc = this.state.accounts.find((a) => a.id === accountId);
    if (!acc || !acc.isEnabled || this.state.refreshingIds.has(accountId)) return;
    this.state.refreshingIds.add(accountId);
    this.emit();
    try {
      const next = await ipc.refreshAccount(accountId);
      this.applyPayload(next);
      await this.loadHistory(accountId);
    } finally {
      this.state.refreshingIds.delete(accountId);
      this.emit();
    }
  }

  async saveAccount(account: AgentAccount, selectAfter = false) {
    const next = await ipc.saveAccount(account);
    this.applyPayload(next);
    if (selectAfter) {
      this.selectAgent(account.id);
    }
    this.closeModal();
  }

  async deleteAccount(accountId: string) {
    const next = await ipc.deleteAccount(accountId);
    if (this.state.selection.kind === 'agent' && this.state.selection.id === accountId) {
      this.state.selection = { kind: 'overview' };
    }
    this.state.modal = null;
    this.applyPayload(next);
    this.showToast('Agent deleted', 'info');
  }

  async duplicateAccount(accountId: string) {
    const { state: next, newAccountId } = await ipc.duplicateAccount(accountId);
    this.applyPayload(next);
    if (newAccountId) {
      this.selectAgent(newAccountId);
    }
    this.showToast('Agent duplicated', 'success');
  }

  async toggleAccountEnabled(accountId: string) {
    const acc = this.state.accounts.find((a) => a.id === accountId);
    if (!acc) return;
    const next = await ipc.toggleAccountEnabled(accountId, !acc.isEnabled);
    this.applyPayload(next);
  }

  async reorderAccounts(orderedIds: string[]) {
    const next = await ipc.reorderAccounts(orderedIds);
    this.applyPayload(next);
  }

  async updateManualUsage(accountId: string, updates: ManualWindowUpdate[]) {
    const next = await ipc.updateManualUsage(accountId, updates);
    this.applyPayload(next);
    this.closeModal();
    this.showToast('Usage updated', 'success');
  }

  async copyDiagnostics(accountId: string) {
    const text = await ipc.getDiagnostics(accountId);
    try {
      await navigator.clipboard.writeText(text);
      this.showToast('Diagnostics copied to clipboard', 'success');
    } catch {
      this.showToast('Could not access clipboard', 'warning');
    }
  }

  async scanAgents() {
    try {
      this.state.detections = await ipc.scanAgents();
      this.emit();
    } catch {
      this.state.detections = [];
      this.emit();
    }
  }

  async saveSettings(patch: Partial<AppSettings>) {
    const merged: AppSettings = { ...this.state.settings, ...patch };
    this.state.settings = merged;
    applyTheme(merged.appearance, this.state.omarchyTheme);
    this.emit();
    const next = await ipc.saveSettings(merged);
    this.applyPayload(next);
  }

  async resetSettings() {
    const next = await ipc.resetSettings();
    this.applyPayload(next);
    this.showToast('Settings reset to defaults', 'info');
  }

  previewOmarchyPreset(presetKey: string) {
    const theme = OMARCHY_PRESETS[presetKey];
    if (!theme) return;
    ipc.demo.setOmarchyPreset(presetKey);
    this.state.omarchyTheme = theme;
    if (this.state.settings.appearance !== 'omarchy') {
      void this.saveSettings({ appearance: 'omarchy' });
    } else {
      applyTheme('omarchy', theme);
      this.emit();
    }
  }

  async loadAIRewire() {
    try {
      this.state.aiRewire = await ipc.getAiRewireStatus();
      this.emit();
    } catch {
      this.state.aiRewire = null;
    }
  }

  async runAiRewireQuick() {
    if (this.state.aiRewire?.running) return;
    if (this.state.aiRewire && !this.state.aiRewire.available) {
      await this.loadAIRewire();
      if (!this.state.aiRewire?.available) {
        this.showToast(
          this.state.aiRewire?.statusText || 'AI-Rewire is not installed',
          'warning'
        );
        return;
      }
    }
    this.state.aiRewire = this.state.aiRewire
      ? { ...this.state.aiRewire, running: true }
      : {
          available: true,
          running: true,
          sessionCount: 0,
          memoryFileCount: 0,
          profile: '',
          profileBytes: 0,
          profileCapBytes: 1375,
          operatingMemory: '',
          operatingMemoryBytes: 0,
          operatingMemoryCapBytes: 2200,
          skills: [],
          statusText: 'Rebuilding shared brain…',
        };
    this.emit();
    try {
      const next = await ipc.runAiRewire();
      this.state.aiRewire = next;
      if (!next.available) {
        this.showToast(next.statusText || 'AI-Rewire is not installed', 'warning');
      } else {
        const summary =
          next.statusText ||
          (next.sessionCount > 0
            ? `AI-Rewire synced · ${next.sessionCount.toLocaleString()} sessions`
            : 'AI-Rewire shared brain synced');
        this.showToast(summary, 'success');
      }
    } catch (err) {
      this.showToast(`AI-Rewire error: ${String(err)}`, 'warning');
    } finally {
      if (this.state.aiRewire) this.state.aiRewire.running = false;
      this.emit();
    }
  }

  async runAIRewire(req: AIRewireActionRequest) {
    if (this.state.aiRewire) {
      this.state.aiRewire = { ...this.state.aiRewire, running: true };
      this.emit();
    }
    try {
      this.state.aiRewire = await ipc.aiRewireAction(req);
      this.showToast(this.state.aiRewire.statusText || 'AI-Rewire updated', 'success');
    } catch (err) {
      this.showToast(`AI-Rewire error: ${String(err)}`, 'warning');
    } finally {
      if (this.state.aiRewire) this.state.aiRewire.running = false;
      this.emit();
    }
  }
}

export const store = new CupoStore();
