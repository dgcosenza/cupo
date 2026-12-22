import './styles/app.css';
import { getAccountIdentity, getAgentTemplate, getProviderDescriptor } from './catalog';
import type { ChartHoverSample } from './charts';
import { escapeHtml, formatLatestOverviewUpdate } from './format';
import { renderAccountIcon, uiIcon } from './icons';
import { ipc } from './ipc';
import { store, type SettingsTabId, type UIState } from './store';
import type { AgentAccount, ProviderKind } from './types';
import { renderDetailHtml } from './views/detail';
import {
  EditorController,
  renderAttentionModalHtml,
  renderConfirmDeleteModalHtml,
  renderScanAgentsModalHtml,
} from './views/editor';
import { renderOverviewHtml } from './views/overview';
import { renderPopoverHtml } from './views/popover';
import { renderAIRewireButtonHtml } from './views/rewire';
import { renderSettingsModalHtml, WAYBAR_SNIPPET } from './views/settings';
import { renderSidebarListHtml, renderSidebarShellHtml } from './views/sidebar';
import { collectUpdateUsagePayload, renderUpdateUsageModalHtml } from './views/updateUsage';

const editor = new EditorController(store);

function isPopoverMode(): boolean {
  const params = new URLSearchParams(window.location.search);
  return params.get('view') === 'popover';
}

function downloadTextFile(filename: string, content: string, mime: string) {
  const blob = new Blob([content], { type: mime });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

function pickJsonFile(): Promise<string | null> {
  return new Promise((resolve) => {
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = '.json,application/json';
    input.onchange = async () => {
      const file = input.files?.[0];
      if (!file) {
        resolve(null);
        return;
      }
      resolve(await file.text());
    };
    input.click();
  });
}

function canManuallyUpdate(account: AgentAccount, state: UIState): boolean {
  const identity = getAccountIdentity(account);
  const snap = state.snapshots[account.id];
  return (
    identity.isManuallyTracked ||
    snap?.source === 'manual' ||
    (account.provider === 'geminiApp' &&
      account.manualWindows.length > 0 &&
      snap?.source === 'demo')
  );
}

function renderTopHeaderHtml(state: UIState): string {
  const anyEnabled = state.accounts.some((a) => a.isEnabled);
  const rewireBtn = renderAIRewireButtonHtml(state, 'toolbar');

  if (state.selection.kind === 'overview') {
    const sub = formatLatestOverviewUpdate(state.snapshots, state.now);
    return `<header class="topbar">
      <div class="topbar-titles">
        <div class="topbar-title">Overview</div>
        <div class="topbar-subtitle">${escapeHtml(sub)}</div>
      </div>
      <div class="topbar-actions">
        ${rewireBtn}
        <div class="toolbar-pill">
          <button
            type="button"
            class="toolbar-pill-btn${state.refreshingAll ? ' is-spinning' : ''}"
            data-action="refresh-all"
            ${anyEnabled ? '' : 'disabled'}
            title="Refresh every agent (Ctrl+R)"
            aria-label="Refresh every agent"
          >${uiIcon('refresh', 15)}</button>
          <span class="toolbar-pill-sep" aria-hidden="true"></span>
          <button
            type="button"
            class="toolbar-pill-btn"
            data-action="open-add"
            title="Add Agent… (Ctrl+N)"
            aria-label="Add Agent"
          >${uiIcon('plus', 16)}</button>
        </div>
      </div>
    </header>`;
  }

  const selectedAgentId = state.selection.id;
  const account = state.accounts.find((a) => a.id === selectedAgentId);
  if (!account) {
    return `<header class="topbar">
      <div class="topbar-titles"><div class="topbar-title">Agent</div></div>
      <div class="topbar-actions">${rewireBtn}</div>
    </header>`;
  }

  const isManual = canManuallyUpdate(account, state);
  const isRefreshing = state.refreshingAll || state.refreshingIds.has(account.id);

  return `<header class="topbar">
    <div class="topbar-titles">
      <div class="topbar-title">${escapeHtml(account.name)}</div>
    </div>
    <div class="topbar-actions">
      ${rewireBtn}
      <div class="toolbar-pill">
        <button
          type="button"
          class="toolbar-pill-btn${isRefreshing ? ' is-spinning' : ''}"
          data-action="refresh-account"
          data-account-id="${escapeHtml(account.id)}"
          ${account.isEnabled ? '' : 'disabled'}
          title="Refresh ${escapeHtml(account.name)} (Ctrl+Shift+R)"
          aria-label="Refresh agent"
        >${uiIcon('refresh', 15)}</button>
        <span class="toolbar-pill-sep" aria-hidden="true"></span>
        <button
          type="button"
          class="toolbar-pill-btn"
          data-action="edit-account"
          data-account-id="${escapeHtml(account.id)}"
          title="Edit Agent… (Ctrl+E)"
          aria-label="Edit agent"
        >${uiIcon('pencil', 14)}</button>
      </div>
      <div class="more-menu-wrap">
        <button
          type="button"
          class="toolbar-circle-btn"
          data-action="toggle-more-menu"
          aria-haspopup="menu"
          aria-expanded="${state.moreMenuOpen ? 'true' : 'false'}"
          title="More actions"
          aria-label="More actions"
        >${uiIcon('more', 15)}</button>
        ${
          state.moreMenuOpen
            ? `<div class="dropdown-menu" role="menu">
                ${
                  isManual
                    ? `<button type="button" class="dropdown-item" role="menuitem" data-action="update-usage" data-account-id="${escapeHtml(account.id)}">Update Usage… <span class="shortcut">Ctrl+U</span></button>`
                    : ''
                }
                <button type="button" class="dropdown-item" role="menuitem" data-action="toggle-enabled" data-account-id="${escapeHtml(account.id)}">${account.isEnabled ? 'Pause Tracking' : 'Resume Tracking'}</button>
                <button type="button" class="dropdown-item" role="menuitem" data-action="duplicate-account" data-account-id="${escapeHtml(account.id)}">Duplicate <span class="shortcut">Ctrl+D</span></button>
                <button type="button" class="dropdown-item" role="menuitem" data-action="copy-diagnostics" data-account-id="${escapeHtml(account.id)}">Copy Diagnostics</button>
                <div class="dropdown-sep"></div>
                <button type="button" class="dropdown-item dropdown-item--danger" role="menuitem" data-action="confirm-delete" data-account-id="${escapeHtml(account.id)}">Delete… <span class="shortcut">Ctrl+⌫</span></button>
              </div>`
            : ''
        }
      </div>
    </div>
  </header>`;
}

function renderContextMenuHtml(state: UIState): string {
  if (!state.contextMenu) return '';
  const { accountId, x, y } = state.contextMenu;
  const account = state.accounts.find((a) => a.id === accountId);
  if (!account) return '';
  const identity = getAccountIdentity(account);
  const isManual = canManuallyUpdate(account, state);

  const clampedX = Math.min(x, Math.max(8, window.innerWidth - 220));
  const clampedY = Math.min(y, Math.max(8, window.innerHeight - 280));

  return `<div class="context-menu" role="menu" style="left:${clampedX}px;top:${clampedY}px;">
    <button type="button" class="dropdown-item" role="menuitem" data-action="refresh-account" data-account-id="${escapeHtml(account.id)}" ${account.isEnabled ? '' : 'disabled'}>Refresh</button>
    <button type="button" class="dropdown-item" role="menuitem" data-action="edit-account" data-account-id="${escapeHtml(account.id)}">Edit…</button>
    ${
      isManual
        ? `<button type="button" class="dropdown-item" role="menuitem" data-action="update-usage" data-account-id="${escapeHtml(account.id)}">Update Usage…</button>`
        : ''
    }
    <button type="button" class="dropdown-item" role="menuitem" data-action="duplicate-account" data-account-id="${escapeHtml(account.id)}">Duplicate</button>
    <button type="button" class="dropdown-item" role="menuitem" data-action="toggle-enabled" data-account-id="${escapeHtml(account.id)}">${account.isEnabled ? 'Disable' : 'Enable'}</button>
    ${
      identity.usagePageUrl
        ? `<button type="button" class="dropdown-item" role="menuitem" data-action="open-url" data-url="${escapeHtml(identity.usagePageUrl)}">Open Usage Page</button>`
        : ''
    }
    <button type="button" class="dropdown-item" role="menuitem" data-action="copy-diagnostics" data-account-id="${escapeHtml(account.id)}">Copy Diagnostics</button>
    <div class="dropdown-sep"></div>
    <button type="button" class="dropdown-item dropdown-item--danger" role="menuitem" data-action="confirm-delete" data-account-id="${escapeHtml(account.id)}">Delete…</button>
  </div>`;
}

function renderActiveModalHtml(state: UIState): string {
  const modal = state.modal;
  if (!modal) return '';
  switch (modal.kind) {
    case 'addAgent':
    case 'editAgent':
      return editor.renderHtml(state);
    case 'updateUsage':
      return renderUpdateUsageModalHtml(state, modal.accountId);
    case 'settings':
      return renderSettingsModalHtml(state, modal.tab);
    case 'scanAgents':
      return renderScanAgentsModalHtml(state);
    case 'attention':
      return renderAttentionModalHtml(state);
    case 'confirmDelete':
      return renderConfirmDeleteModalHtml(state, modal.accountId);
  }
}

function updatePopoverScrollFades() {
  const el = document.getElementById('popover-scroll');
  if (!el) return;
  const topFade = el.scrollTop > 4;
  const bottomFade = el.scrollTop + el.clientHeight < el.scrollHeight - 4;
  el.classList.toggle('has-top-fade', topFade);
  el.classList.toggle('has-bottom-fade', bottomFade);
}

function mountMainShell(root: HTMLElement) {
  root.innerHTML = `<div class="app-shell">
    ${renderSidebarShellHtml(store.state.searchQuery)}
    <div class="main-column">
      <div id="topbar-host"></div>
      <main id="content-host" class="main-content" tabindex="-1"></main>
    </div>
    <div id="modal-host"></div>
    <div id="context-menu-host"></div>
    <div id="toast-host" aria-live="polite"></div>
  </div>`;
}

function renderApp(root: HTMLElement, popover: boolean) {
  const state = store.state;

  if (popover) {
    document.body.classList.add('is-popover-view');
    const prevScroll = document.getElementById('popover-scroll')?.scrollTop ?? 0;
    root.innerHTML = renderPopoverHtml(state);
    const scroller = document.getElementById('popover-scroll');
    if (scroller) {
      scroller.scrollTop = prevScroll;
      scroller.addEventListener('scroll', updatePopoverScrollFades, { passive: true });
      updatePopoverScrollFades();
    }
    return;
  }

  if (!document.getElementById('sidebar-list')) {
    mountMainShell(root);
  }

  // Update sidebar list without disturbing search input focus
  const sidebarList = document.getElementById('sidebar-list');
  if (sidebarList) {
    sidebarList.innerHTML = renderSidebarListHtml(state);
  }
  const searchClear = document.getElementById('sidebar-search-clear');
  if (searchClear) {
    searchClear.classList.toggle('hidden', state.searchQuery.length === 0);
  }

  const topbarHost = document.getElementById('topbar-host');
  if (topbarHost) {
    topbarHost.innerHTML = renderTopHeaderHtml(state);
  }

  const contentHost = document.getElementById('content-host');
  if (contentHost) {
    const activeEl = document.activeElement;
    const isEditingNotes = activeEl?.id === 'detail-notes-textarea';
    if (!isEditingNotes) {
      const prevScroll = contentHost.scrollTop;
      contentHost.innerHTML =
        state.selection.kind === 'overview'
          ? renderOverviewHtml(state)
          : renderDetailHtml(state, state.selection.id);
      contentHost.scrollTop = prevScroll;
    }
  }

  // Modal rendering: preserve gallery search focus if already in gallery stage
  const modalHost = document.getElementById('modal-host');
  if (modalHost) {
    const activeId = document.activeElement?.id;
    if (
      state.modal?.kind === 'addAgent' &&
      editor.data?.stage === 'gallery' &&
      activeId === 'gallery-search-input'
    ) {
      const scrollBody = document.getElementById('gallery-scroll-body');
      if (scrollBody) {
        scrollBody.innerHTML = editor.renderGalleryGridHtml(state);
      }
    } else if (
      state.modal?.kind === 'settings' &&
      (activeId === 'ai-rewire-profile' || activeId === 'ai-rewire-memory')
    ) {
      // Do not clobber active Hermes textareas while typing
    } else {
      modalHost.innerHTML = renderActiveModalHtml(state);
    }
  }

  const ctxHost = document.getElementById('context-menu-host');
  if (ctxHost) {
    ctxHost.innerHTML = renderContextMenuHtml(state);
  }

  const toastHost = document.getElementById('toast-host');
  if (toastHost) {
    toastHost.innerHTML = state.toast
      ? `<div class="toast toast--${state.toast.tone}">${escapeHtml(state.toast.text)}</div>`
      : '';
  }
}

let draggedAccountId: string | null = null;

function wireEvents(root: HTMLElement, popover: boolean) {
  // Click delegation
  root.addEventListener('click', (ev) => {
    const target = ev.target as HTMLElement | null;
    if (!target) return;

    // Close open menus if clicking outside
    if (!target.closest('.context-menu') && !target.closest('.more-menu-wrap')) {
      store.closeMenus();
    }

    // Popover specific actions
    if (popover) {
      const openAgent = target.closest<HTMLElement>('[data-popover-open-agent]');
      if (openAgent) {
        void ipc.openMainWindow(openAgent.getAttribute('data-popover-open-agent'), false);
        return;
      }
      if (target.closest('[data-popover-open-main]')) {
        void ipc.openMainWindow(null, false);
        return;
      }
      if (target.closest('[data-popover-settings]')) {
        void ipc.openMainWindow(null, true);
        return;
      }
      if (target.closest('[data-popover-quit]')) {
        void ipc.quitApp();
        return;
      }
      if (target.closest('[data-action="refresh-all"]')) {
        void store.refreshAll();
        return;
      }
      if (target.closest('[data-action="ai-rewire-run"]')) {
        void store.runAiRewireQuick();
        return;
      }
      return;
    }

    // Backdrop click closes modal (respecting dirty guard in editor)
    if (target.hasAttribute('data-modal-backdrop')) {
      if (store.state.modal?.kind === 'addAgent' || store.state.modal?.kind === 'editAgent') {
        editor.requestCancel();
      } else {
        store.closeModal();
      }
      return;
    }

    // Clear search
    if (target.closest('#sidebar-search-clear')) {
      const inp = document.getElementById('sidebar-search-input') as HTMLInputElement | null;
      if (inp) {
        inp.value = '';
        inp.focus();
      }
      store.setSearchQuery('');
      return;
    }

    // Sidebar Overview / Agent selection
    if (target.closest('[data-select-overview]')) {
      store.selectOverview();
      return;
    }
    const selectAgentBtn = target.closest<HTMLElement>('[data-select-agent]');
    if (selectAgentBtn) {
      const id = selectAgentBtn.getAttribute('data-select-agent');
      if (id) store.selectAgent(id);
      return;
    }

    // Editor interactions
    const pickKind = target.closest<HTMLElement>('[data-editor-pick-kind]');
    if (pickKind) {
      editor.chooseProvider(pickKind.getAttribute('data-editor-pick-kind') as ProviderKind);
      return;
    }
    const pickTemplate = target.closest<HTMLElement>('[data-editor-pick-template]');
    if (pickTemplate) {
      editor.chooseTemplate(pickTemplate.getAttribute('data-editor-pick-template')!);
      return;
    }
    if (target.closest('[data-editor-back]')) {
      editor.backToGallery();
      return;
    }
    if (target.closest('[data-editor-cancel]')) {
      editor.requestCancel();
      return;
    }
    if (target.closest('[data-editor-keep-editing]')) {
      if (editor.data) {
        editor.data.confirmDiscard = false;
        store.emit();
      }
      return;
    }
    if (target.closest('[data-editor-discard]')) {
      editor.close();
      store.closeModal();
      return;
    }
    if (target.closest('[data-editor-save]')) {
      void editor.save();
      return;
    }
    if (target.closest('[data-editor-test-conn]')) {
      void editor.runTestConnection();
      return;
    }
    if (target.closest('[data-editor-add-window]')) {
      editor.addManualWindow();
      return;
    }
    const remWin = target.closest<HTMLElement>('[data-editor-remove-window]');
    if (remWin) {
      editor.removeManualWindow(Number(remWin.getAttribute('data-editor-remove-window')));
      return;
    }
    const iconSrcBtn = target.closest<HTMLElement>('[data-editor-icon-source]');
    if (iconSrcBtn && editor.data?.draft) {
      const mode = iconSrcBtn.getAttribute('data-editor-icon-source');
      editor.data.draft.symbolName = mode === 'symbol' ? editor.data.draft.symbolName || 'sparkles' : null;
      store.emit();
      return;
    }
    const symBtn = target.closest<HTMLElement>('[data-editor-symbol]');
    if (symBtn && editor.data?.draft) {
      editor.data.draft.symbolName = symBtn.getAttribute('data-editor-symbol');
      store.emit();
      return;
    }
    const tintBtn = target.closest<HTMLElement>('[data-editor-tint]');
    if (tintBtn && editor.data?.draft) {
      const hex = tintBtn.getAttribute('data-editor-tint') || null;
      editor.data.draft.tintHex = hex;
      const prev = document.getElementById('editor-icon-preview');
      if (prev) prev.innerHTML = renderAccountIcon(editor.data.draft, 56);
      store.emit();
      return;
    }

    // Settings tab switching
    const settingsTab = target.closest<HTMLElement>('[data-settings-tab]');
    if (settingsTab) {
      store.openModal({
        kind: 'settings',
        tab: settingsTab.getAttribute('data-settings-tab') as SettingsTabId,
      });
      return;
    }

    // Notification threshold steppers
    const threshStep = target.closest<HTMLElement>('[data-threshold-step]');
    if (threshStep) {
      const idx = Number(threshStep.getAttribute('data-threshold-idx'));
      const delta = Number(threshStep.getAttribute('data-threshold-step'));
      const cur = [...store.state.settings.warningThresholds].sort((a, b) => a - b);
      if (cur[idx] != null) {
        cur[idx] = Math.max(50, Math.min(99, cur[idx] + delta));
        void store.saveSettings({ warningThresholds: Array.from(new Set(cur)).sort((a, b) => a - b) });
      }
      return;
    }
    const threshRem = target.closest<HTMLElement>('[data-threshold-remove]');
    if (threshRem) {
      const idx = Number(threshRem.getAttribute('data-threshold-remove'));
      const cur = [...store.state.settings.warningThresholds].sort((a, b) => a - b);
      if (cur.length > 1) {
        cur.splice(idx, 1);
        void store.saveSettings({ warningThresholds: cur });
      }
      return;
    }
    if (target.closest('[data-threshold-add]')) {
      const cur = [...store.state.settings.warningThresholds].sort((a, b) => a - b);
      if (cur.length < 3) {
        const candidates = [90, 75, 95, 85, 60, 50];
        const nextVal = candidates.find((c) => !cur.includes(c)) ?? 70;
        void store.saveSettings({ warningThresholds: [...cur, nextVal].sort((a, b) => a - b) });
      }
      return;
    }

    // Attention sheet selection
    const attnSel = target.closest<HTMLElement>('[data-attention-select]');
    if (attnSel) {
      const id = attnSel.getAttribute('data-attention-select');
      store.closeModal();
      if (id) store.selectAgent(id);
      return;
    }

    // General actions
    const actionEl = target.closest<HTMLElement>('[data-action]');
    if (actionEl) {
      ev.stopPropagation();
      const action = actionEl.getAttribute('data-action');
      const accountId = actionEl.getAttribute('data-account-id');
      void handleAction(action!, accountId, actionEl);
      return;
    }

    // Overview card click (opens detail view)
    const cardEl = target.closest<HTMLElement>('[data-card-agent]');
    if (cardEl) {
      const id = cardEl.getAttribute('data-card-agent');
      if (id) store.selectAgent(id);
    }
  });

  // Input & Change delegation
  root.addEventListener('input', (ev) => {
    const el = ev.target as HTMLElement | null;
    if (!el) return;

    if (el.id === 'sidebar-search-input' && el instanceof HTMLInputElement) {
      store.setSearchQuery(el.value);
      return;
    }

    if (el.id === 'gallery-search-input' && el instanceof HTMLInputElement && editor.data) {
      editor.data.gallerySearch = el.value;
      const body = document.getElementById('gallery-scroll-body');
      if (body) body.innerHTML = editor.renderGalleryGridHtml(store.state);
      return;
    }

    if (el.id === 'detail-notes-textarea' && el instanceof HTMLTextAreaElement) {
      const orig = el.getAttribute('data-original-notes') ?? '';
      const saveBtn = document.getElementById('detail-save-notes-btn');
      if (saveBtn) saveBtn.classList.toggle('hidden', el.value === orig);
      return;
    }

    // Update Usage sheet live slider display
    const uuSliderId = el.getAttribute('data-uu-slider');
    if (uuSliderId && el instanceof HTMLInputElement) {
      el.setAttribute('data-uu-touched', '1');
      const disp = document.querySelector(`[data-uu-display="${uuSliderId}"]`);
      if (disp) disp.textContent = `${el.value}%`;
      return;
    }
    const uuAnchorId = el.getAttribute('data-uu-anchor');
    if (uuAnchorId && el instanceof HTMLInputElement) {
      el.setAttribute('data-uu-placeholder', '0');
      return;
    }

    // Live byte counters for AI-Rewire Hermes textareas
    if (el.id === 'ai-rewire-profile' && el instanceof HTMLTextAreaElement && store.state.aiRewire) {
      const bytes = new TextEncoder().encode(el.value).length;
      const cap = store.state.aiRewire.profileCapBytes;
      const lbl = document.getElementById('ai-rewire-profile-cap');
      if (lbl) {
        lbl.textContent = `${bytes} / ${cap} B`;
        lbl.classList.toggle('is-over', bytes > cap);
      }
      return;
    }
    if (el.id === 'ai-rewire-memory' && el instanceof HTMLTextAreaElement && store.state.aiRewire) {
      const bytes = new TextEncoder().encode(el.value).length;
      const cap = store.state.aiRewire.operatingMemoryCapBytes;
      const lbl = document.getElementById('ai-rewire-memory-cap');
      if (lbl) {
        lbl.textContent = `${bytes} / ${cap} B`;
        lbl.classList.toggle('is-over', bytes > cap);
      }
      return;
    }

    editor.updateDraftField(el);
  });

  root.addEventListener('change', (ev) => {
    const el = ev.target as HTMLElement | null;
    if (!el) return;

    const settingKey = el.getAttribute('data-setting');
    if (settingKey && el instanceof HTMLSelectElement) {
      if (settingKey === 'refreshIntervalSeconds') {
        void store.saveSettings({ refreshIntervalSeconds: Number(el.value) });
      } else if (settingKey === 'menuBarAccountId') {
        void store.saveSettings({ menuBarAccountId: el.value || null });
      } else {
        void store.saveSettings({ [settingKey]: el.value });
      }
      return;
    }

    const boolKey = el.getAttribute('data-setting-bool');
    if (boolKey && el instanceof HTMLInputElement) {
      void store.saveSettings({ [boolKey]: el.checked });
      return;
    }

    editor.updateDraftField(el);
  });

  // Right-click context menu on sidebar rows & overview cards
  root.addEventListener('contextmenu', (ev) => {
    if (popover) return;
    const target = ev.target as HTMLElement | null;
    const row = target?.closest<HTMLElement>('.sidebar-agent-row, .agent-card');
    const accountId = row?.getAttribute('data-account-id');
    if (!accountId) return;
    ev.preventDefault();
    store.openContextMenu(accountId, ev.clientX, ev.clientY);
  });

  // HTML5 Drag & Drop reordering in sidebar (disabled while search query is active)
  root.addEventListener('dragstart', (ev) => {
    if (store.state.searchQuery.trim().length > 0) {
      ev.preventDefault();
      return;
    }
    const row = (ev.target as HTMLElement | null)?.closest<HTMLElement>('.sidebar-agent-row');
    const id = row?.getAttribute('data-account-id');
    if (!id || !ev.dataTransfer) return;
    draggedAccountId = id;
    row!.classList.add('is-dragging');
    ev.dataTransfer.effectAllowed = 'move';
    ev.dataTransfer.setData('text/plain', id);
  });

  root.addEventListener('dragover', (ev) => {
    if (!draggedAccountId) return;
    const row = (ev.target as HTMLElement | null)?.closest<HTMLElement>('.sidebar-agent-row');
    if (!row) return;
    ev.preventDefault();
    if (ev.dataTransfer) ev.dataTransfer.dropEffect = 'move';
    document.querySelectorAll('.sidebar-agent-row.is-drop-target').forEach((n) => {
      if (n !== row) n.classList.remove('is-drop-target');
    });
    if (row.getAttribute('data-account-id') !== draggedAccountId) {
      row.classList.add('is-drop-target');
    }
  });

  root.addEventListener('drop', (ev) => {
    if (!draggedAccountId) return;
    const row = (ev.target as HTMLElement | null)?.closest<HTMLElement>('.sidebar-agent-row');
    const targetId = row?.getAttribute('data-account-id');
    if (!targetId || targetId === draggedAccountId) return;
    ev.preventDefault();
    const ids = store.state.accounts.map((a) => a.id);
    const from = ids.indexOf(draggedAccountId);
    const to = ids.indexOf(targetId);
    if (from >= 0 && to >= 0) {
      ids.splice(from, 1);
      ids.splice(to, 0, draggedAccountId);
      void store.reorderAccounts(ids);
    }
    draggedAccountId = null;
  });

  root.addEventListener('dragend', () => {
    draggedAccountId = null;
    document.querySelectorAll('.is-dragging, .is-drop-target').forEach((n) => {
      n.classList.remove('is-dragging', 'is-drop-target');
    });
  });

  // Interactive hover tooltips for detail history charts
  const chartSamplesCache = new WeakMap<HTMLElement, ChartHoverSample[]>();
  const getChartSamples = (plot: HTMLElement): ChartHoverSample[] => {
    const cached = chartSamplesCache.get(plot);
    if (cached) return cached;
    const raw = plot.getAttribute('data-chart-samples');
    if (!raw) return [];
    try {
      const parsed = JSON.parse(raw) as ChartHoverSample[];
      if (Array.isArray(parsed)) {
        chartSamplesCache.set(plot, parsed);
        return parsed;
      }
    } catch {
      // ignore malformed chart metadata
    }
    return [];
  };

  const hideChartHover = (plot: HTMLElement) => {
    plot.querySelector('.chart-hover-crosshair')?.classList.add('hidden');
    plot.querySelector('.chart-hover-dot')?.classList.add('hidden');
    plot.querySelector('.history-chart-tooltip')?.classList.add('hidden');
  };

  root.addEventListener('mousemove', (ev) => {
    const plot = (ev.target as HTMLElement | null)?.closest<HTMLElement>('.history-chart-plot');
    if (!plot) return;
    const samples = getChartSamples(plot);
    if (samples.length === 0) return;
    const rect = plot.getBoundingClientRect();
    if (rect.width <= 0) return;
    const cursorPct = Math.max(0, Math.min(100, ((ev.clientX - rect.left) / rect.width) * 100));
    let nearest = samples[0];
    let bestDist = Math.abs(nearest.xPct - cursorPct);
    for (let i = 1; i < samples.length; i++) {
      const dist = Math.abs(samples[i].xPct - cursorPct);
      if (dist < bestDist) {
        bestDist = dist;
        nearest = samples[i];
      }
    }

    const line = plot.querySelector<HTMLElement>('.chart-hover-crosshair');
    const dot = plot.querySelector<HTMLElement>('.chart-hover-dot');
    const tip = plot.querySelector<HTMLElement>('.history-chart-tooltip');
    if (line) {
      line.style.left = `${nearest.xPct}%`;
      line.classList.remove('hidden');
    }
    if (dot) {
      dot.style.left = `${nearest.xPct}%`;
      dot.style.top = `${nearest.yPct}%`;
      dot.classList.remove('hidden');
    }
    if (tip) {
      tip.textContent = `${nearest.used} used · ${nearest.left} left · ${nearest.time}`;
      tip.classList.toggle('is-right-aligned', nearest.xPct > 62);
      tip.style.left = `${Math.max(4, Math.min(96, nearest.xPct))}%`;
      tip.classList.remove('hidden');
    }
  });

  root.addEventListener('mouseout', (ev) => {
    const plot = (ev.target as HTMLElement | null)?.closest<HTMLElement>('.history-chart-plot');
    if (!plot) return;
    const next = ev.relatedTarget as Node | null;
    if (next && plot.contains(next)) return;
    hideChartHover(plot);
  });

  // Keyboard support for agent card Enter/Space
  root.addEventListener('keydown', (ev) => {
    if (ev.key === 'Enter' || ev.key === ' ') {
      const card = (ev.target as HTMLElement | null)?.closest<HTMLElement>('.agent-card');
      if (card && ev.target === card) {
        ev.preventDefault();
        const id = card.getAttribute('data-card-agent');
        if (id) store.selectAgent(id);
      }
    }
  });
}

async function handleAction(action: string, accountId: string | null, el: HTMLElement) {
  store.closeMenus();

  switch (action) {
    case 'open-add':
      editor.openAdd();
      store.openModal({ kind: 'addAgent' });
      break;
    case 'open-settings':
      store.openModal({ kind: 'settings', tab: 'general' });
      break;
    case 'open-scan':
      store.openModal({ kind: 'scanAgents' });
      break;
    case 'open-attention':
      store.openModal({ kind: 'attention' });
      break;
    case 'close-modal':
      editor.close();
      store.closeModal();
      break;
    case 'dismiss-storage-warning':
      store.dismissStorageWarning();
      break;
    case 'refresh-all':
      await store.refreshAll();
      break;
    case 'refresh-account':
      if (accountId) await store.refreshAccount(accountId);
      break;
    case 'edit-account': {
      const acc = store.state.accounts.find((a) => a.id === accountId);
      if (acc) {
        editor.openEdit(acc);
        store.openModal({ kind: 'editAgent', accountId: acc.id });
      }
      break;
    }
    case 'update-usage':
      if (accountId) store.openModal({ kind: 'updateUsage', accountId });
      break;
    case 'save-update-usage': {
      const form = document.getElementById('update-usage-form');
      if (form && accountId) {
        const updates = collectUpdateUsagePayload(form);
        await store.updateManualUsage(accountId, updates);
      }
      break;
    }
    case 'duplicate-account':
      if (accountId) await store.duplicateAccount(accountId);
      break;
    case 'toggle-enabled':
      if (accountId) await store.toggleAccountEnabled(accountId);
      break;
    case 'copy-diagnostics':
      if (accountId) await store.copyDiagnostics(accountId);
      break;
    case 'confirm-delete':
      if (accountId) {
        editor.close();
        store.openModal({ kind: 'confirmDelete', accountId });
      }
      break;
    case 'execute-delete':
      if (accountId) await store.deleteAccount(accountId);
      break;
    case 'toggle-more-menu':
      store.toggleMoreMenu();
      break;
    case 'open-url': {
      const url = el.getAttribute('data-url');
      if (url) await ipc.openExternalUrl(url);
      break;
    }
    case 'save-detail-notes': {
      const ta = document.getElementById('detail-notes-textarea') as HTMLTextAreaElement | null;
      const acc = store.state.accounts.find((a) => a.id === accountId);
      if (ta && acc) {
        const updated: AgentAccount = { ...structuredClone(acc), notes: ta.value };
        await store.saveAccount(updated, false);
        store.showToast('Notes saved', 'success');
      }
      break;
    }
    case 'add-scanned-agents': {
      const boxes = document.querySelectorAll<HTMLInputElement>('.scan-checkbox:checked');
      let added = 0;
      for (const box of Array.from(boxes)) {
        const tmplId = box.getAttribute('data-scan-template');
        const kind = box.getAttribute('data-scan-kind') as ProviderKind;
        const now = new Date();
        if (tmplId) {
          const t = getAgentTemplate(tmplId);
          if (t) {
            await store.saveAccount({
              id: crypto.randomUUID().toUpperCase(),
              name: t.displayName,
              provider: 'manual',
              isEnabled: true,
              notes: '',
              settings: { templateID: t.id },
              manualWindows: t.windows.map((tw) => ({
                id: crypto.randomUUID().toUpperCase(),
                title: tw.title,
                kind: tw.kind,
                periodSeconds: tw.periodSeconds,
                anchor: new Date(now.getTime() + tw.periodSeconds * 1000).toISOString(),
                usedPercent: 0,
                usedUpdatedAt: '0001-01-01T00:00:00Z',
                followsCalendarMonth: Boolean(tw.followsCalendarMonth),
                scheduleIsPlaceholder: true,
              })),
              createdAt: now.toISOString(),
              sortIndex: store.state.accounts.length,
            });
            added += 1;
          }
        } else if (kind) {
          const d = getProviderDescriptor(kind);
          await store.saveAccount({
            id: crypto.randomUUID().toUpperCase(),
            name: d.displayName,
            provider: kind,
            isEnabled: true,
            notes: '',
            settings: {},
            manualWindows: [],
            createdAt: now.toISOString(),
            sortIndex: store.state.accounts.length,
          });
          added += 1;
        }
      }
      store.closeModal();
      if (added > 0) store.showToast(`Added ${added} ${added === 1 ? 'agent' : 'agents'}`, 'success');
      break;
    }
    case 'preview-omarchy': {
      const preset = el.getAttribute('data-omarchy-preset');
      if (preset) store.previewOmarchyPreset(preset);
      break;
    }
    case 'copy-waybar':
      try {
        await navigator.clipboard.writeText(WAYBAR_SNIPPET);
        store.showToast('Waybar JSONC snippet copied', 'success');
      } catch {
        store.showToast('Could not copy snippet', 'warning');
      }
      break;
    case 'reset-settings':
      if (window.confirm('Reset every preference back to defaults? Agents, usage history and sign-ins are kept.')) {
        await store.resetSettings();
      }
      break;
    case 'send-test-notification':
      await ipc.sendTestNotification();
      store.showToast(
        store.state.isDemo
          ? 'Test notification previewed (demo mode)'
          : 'Test notification sent',
        'success'
      );
      break;
    case 'export-backup': {
      const json = await ipc.exportBackup();
      const day = new Date().toISOString().slice(0, 10);
      downloadTextFile(`Cupo Backup ${day}.json`, json, 'application/json');
      store.showToast('Backup exported', 'success');
      break;
    }
    case 'import-backup': {
      const text = await pickJsonFile();
      if (!text) break;
      try {
        const parsed = JSON.parse(text) as { accounts?: unknown[] };
        const count = Array.isArray(parsed.accounts) ? parsed.accounts.length : 0;
        if (
          window.confirm(
            `Restore ${count} ${count === 1 ? 'agent' : 'agents'}? This replaces your current agents and settings.`
          )
        ) {
          const next = await ipc.importBackup(text);
          store.applyPayload(next);
          store.showToast('Backup restored', 'success');
        }
      } catch {
        store.showToast('Invalid Cupo backup file', 'warning');
      }
      break;
    }
    case 'export-csv': {
      const csv = await ipc.exportHistoryCsv();
      const day = new Date().toISOString().slice(0, 10);
      downloadTextFile(`Cupo Usage History ${day}.csv`, csv, 'text/csv');
      store.showToast('Usage history CSV exported', 'success');
      break;
    }
    case 'open-data-folder':
      await ipc.openDataFolder();
      if (store.state.isDemo) {
        store.showToast(`Data folder: ${store.state.platform.dataDir ?? '~/.local/share/cupo'}`, 'info');
      }
      break;
    case 'clear-history':
      if (window.confirm('Clear all saved usage history? Agents, sign-ins and current usage are not affected.')) {
        const next = await ipc.clearHistory();
        store.state.historyCache = {};
        store.applyPayload(next);
        store.showToast('Usage history cleared', 'info');
      }
      break;
    case 'ai-rewire-run':
      await store.runAiRewireQuick();
      break;
    case 'ai-rewire-rebuild':
      await store.runAIRewire({ action: 'rebuild' });
      break;
    case 'ai-rewire-save-profile': {
      const ta = document.getElementById('ai-rewire-profile') as HTMLTextAreaElement | null;
      if (ta) await store.runAIRewire({ action: 'saveProfile', content: ta.value });
      break;
    }
    case 'ai-rewire-save-memory': {
      const ta = document.getElementById('ai-rewire-memory') as HTMLTextAreaElement | null;
      if (ta) await store.runAIRewire({ action: 'saveOperatingMemory', content: ta.value });
      break;
    }
    case 'ai-rewire-toggle-lock': {
      const name = el.getAttribute('data-skill-name');
      const locked = el.getAttribute('data-skill-locked') === '1';
      if (name) {
        await store.runAIRewire({ action: locked ? 'unlockSkill' : 'lockSkill', name });
      }
      break;
    }
  }
}

function wireKeyboardShortcuts(popover: boolean) {
  window.addEventListener('keydown', (ev) => {
    const mod = ev.ctrlKey || ev.metaKey;
    const key = ev.key.toLowerCase();

    if (key === 'escape') {
      if (store.state.contextMenu || store.state.moreMenuOpen) {
        ev.preventDefault();
        store.closeMenus();
        return;
      }
      if (store.state.modal) {
        ev.preventDefault();
        if (store.state.modal.kind === 'addAgent' || store.state.modal.kind === 'editAgent') {
          editor.requestCancel();
        } else {
          store.closeModal();
        }
        return;
      }
      return;
    }

    if (mod && key === 'q') {
      ev.preventDefault();
      void ipc.quitApp();
      return;
    }

    if (popover) return;

    // Ctrl+Enter saves open Editor or Update Usage sheet
    if (mod && ev.key === 'Enter' && store.state.modal) {
      if (
        (store.state.modal.kind === 'addAgent' || store.state.modal.kind === 'editAgent') &&
        editor.data?.stage === 'form'
      ) {
        ev.preventDefault();
        void editor.save();
        return;
      }
      if (store.state.modal.kind === 'updateUsage') {
        ev.preventDefault();
        const form = document.getElementById('update-usage-form');
        if (form) {
          void store.updateManualUsage(
            store.state.modal.accountId,
            collectUpdateUsagePayload(form)
          );
        }
        return;
      }
    }

    // Do not hijack editing shortcuts while typing in text inputs/modals
    if (store.state.modal) return;
    const tag = (document.activeElement?.tagName ?? '').toLowerCase();
    const typing = tag === 'input' || tag === 'textarea' || tag === 'select';

    if (mod && ev.altKey && ev.key === 'ArrowDown') {
      ev.preventDefault();
      store.stepAgent(1);
      return;
    }
    if (mod && ev.altKey && ev.key === 'ArrowUp') {
      ev.preventDefault();
      store.stepAgent(-1);
      return;
    }

    if (mod && key === ',') {
      ev.preventDefault();
      store.openModal({ kind: 'settings', tab: 'general' });
      return;
    }
    if (mod && key === 'n') {
      ev.preventDefault();
      editor.openAdd();
      store.openModal({ kind: 'addAgent' });
      return;
    }
    if (mod && key === '1') {
      ev.preventDefault();
      store.selectOverview();
      return;
    }
    if (mod && ev.shiftKey && key === 'b') {
      ev.preventDefault();
      void store.runAiRewireQuick();
      return;
    }
    if (mod && ev.shiftKey && key === 'r') {
      ev.preventDefault();
      if (store.state.selection.kind === 'agent') {
        void store.refreshAccount(store.state.selection.id);
      }
      return;
    }
    if (mod && key === 'r') {
      ev.preventDefault();
      void store.refreshAll();
      return;
    }

    if (typing) return;

    const selectedId =
      store.state.selection.kind === 'agent' ? store.state.selection.id : null;
    if (!selectedId) return;
    const acc = store.state.accounts.find((a) => a.id === selectedId);
    if (!acc) return;

    if (mod && key === 'e') {
      ev.preventDefault();
      editor.openEdit(acc);
      store.openModal({ kind: 'editAgent', accountId: acc.id });
    } else if (mod && key === 'u' && canManuallyUpdate(acc, store.state)) {
      ev.preventDefault();
      store.openModal({ kind: 'updateUsage', accountId: acc.id });
    } else if (mod && key === 'd') {
      ev.preventDefault();
      void store.duplicateAccount(acc.id);
    } else if (mod && ev.key === 'Backspace') {
      ev.preventDefault();
      store.openModal({ kind: 'confirmDelete', accountId: acc.id });
    }
  });
}

async function boot() {
  const root = document.getElementById('app');
  if (!root) return;
  const popover = isPopoverMode();

  store.subscribe(() => renderApp(root, popover));
  wireEvents(root, popover);
  wireKeyboardShortcuts(popover);

  await store.init();

  // Deep link parameters when launched from tray popover
  if (!popover) {
    const params = new URLSearchParams(window.location.search);
    const agentParam = params.get('agent');
    if (agentParam && store.state.accounts.some((a) => a.id === agentParam)) {
      store.selectAgent(agentParam);
    }
    if (params.get('settings') === '1') {
      store.openModal({ kind: 'settings', tab: 'general' });
    }
  }

  // Live 30-second projection recalculation timer (expired windows flip to fresh automatically)
  setInterval(() => {
    store.tickNow();
  }, 30_000);

  // Listen for OS system theme changes when Appearance == 'system'
  if (typeof window.matchMedia === 'function') {
    const mq = window.matchMedia('(prefers-color-scheme: dark)');
    mq.addEventListener('change', () => {
      if (store.state.settings.appearance === 'system') {
        store.applyPayload({
          accounts: store.state.accounts,
          snapshots: store.state.snapshots,
          settings: store.state.settings,
          storageWarning: store.state.storageWarning,
          omarchyTheme: store.state.omarchyTheme,
          platform: store.state.platform,
          isDemo: store.state.isDemo,
        });
      }
    });
  }
}

void boot();
