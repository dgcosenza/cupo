import {
  AGENT_TEMPLATES,
  EDITOR_SYMBOLS,
  EDITOR_TINTS,
  getAccountIdentity,
  getAgentTemplate,
  getProviderDescriptor,
  PROVIDER_CATALOG,
} from '../catalog';
import {
  computeOverviewSummary,
  escapeHtml,
  foldSearch,
  formatClockTime,
  formatPercent,
  formatResetLine,
  manualWindowHasEntered,
} from '../format';
import { renderAccountIcon, renderProviderIcon, renderSymbolGlyphSvg, uiIcon } from '../icons';
import { ipc } from '../ipc';
import type { CupoStore, UIState } from '../store';
import type {
  AgentAccount,
  AgentTemplate,
  ManualWindow,
  ProviderKind,
  TestConnectionResult,
  WindowKind,
} from '../types';

const NEVER_ENTERED = '0001-01-01T00:00:00Z';

function toLocalDateTimeInput(iso: string): string {
  const d = new Date(iso);
  if (!Number.isFinite(d.getTime())) return '';
  const pad = (n: number) => (n < 10 ? `0${n}` : String(n));
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

function fromLocalDateTimeInput(val: string, fallbackIso: string): string {
  if (!val) return fallbackIso;
  const d = new Date(val);
  return Number.isFinite(d.getTime()) ? d.toISOString() : fallbackIso;
}

function makeDraftFromKind(kind: ProviderKind): AgentAccount {
  const desc = getProviderDescriptor(kind);
  const now = new Date();
  const manualWindows: ManualWindow[] =
    kind === 'geminiApp'
      ? [
          {
            id: crypto.randomUUID().toUpperCase(),
            title: '5-hour window',
            kind: 'fiveHour',
            periodSeconds: 5 * 3600,
            anchor: new Date(now.getTime() + 5 * 3600 * 1000).toISOString(),
            usedPercent: 0,
            usedUpdatedAt: NEVER_ENTERED,
            followsCalendarMonth: false,
            scheduleIsPlaceholder: true,
          },
          {
            id: crypto.randomUUID().toUpperCase(),
            title: 'Weekly',
            kind: 'weekly',
            periodSeconds: 7 * 86_400,
            anchor: new Date(now.getTime() + 7 * 86_400 * 1000).toISOString(),
            usedPercent: 0,
            usedUpdatedAt: NEVER_ENTERED,
            followsCalendarMonth: false,
            scheduleIsPlaceholder: true,
          },
        ]
      : kind === 'manual'
        ? [
            {
              id: crypto.randomUUID().toUpperCase(),
              title: '5-hour window',
              kind: 'fiveHour',
              periodSeconds: 5 * 3600,
              anchor: new Date(now.getTime() + 5 * 3600 * 1000).toISOString(),
              usedPercent: 0,
              usedUpdatedAt: NEVER_ENTERED,
              followsCalendarMonth: false,
              scheduleIsPlaceholder: true,
            },
          ]
        : [];

  return {
    id: crypto.randomUUID().toUpperCase(),
    name: desc.displayName,
    provider: kind,
    symbolName: null,
    tintHex: null,
    isEnabled: true,
    notes: '',
    settings: {},
    manualWindows,
    createdAt: now.toISOString(),
    sortIndex: 0,
  };
}

function makeDraftFromTemplate(template: AgentTemplate): AgentAccount {
  const now = new Date();
  return {
    id: crypto.randomUUID().toUpperCase(),
    name: template.displayName,
    provider: 'manual',
    symbolName: null,
    tintHex: null,
    isEnabled: true,
    notes: '',
    settings: { templateID: template.id },
    manualWindows: template.windows.map((tw) => ({
      id: crypto.randomUUID().toUpperCase(),
      title: tw.title,
      kind: tw.kind,
      periodSeconds: tw.periodSeconds,
      anchor: new Date(now.getTime() + tw.periodSeconds * 1000).toISOString(),
      usedPercent: 0,
      usedUpdatedAt: NEVER_ENTERED,
      followsCalendarMonth: Boolean(tw.followsCalendarMonth),
      scheduleIsPlaceholder: true,
    })),
    createdAt: now.toISOString(),
    sortIndex: 0,
  };
}

export interface EditorControllerState {
  mode: 'add' | 'edit';
  stage: 'gallery' | 'form';
  gallerySearch: string;
  draft: AgentAccount | null;
  originalSnapshotJson: string;
  testing: boolean;
  testResult: TestConnectionResult | null;
  confirmDiscard: boolean;
}

export class EditorController {
  data: EditorControllerState | null = null;
  private store: CupoStore;

  constructor(store: CupoStore) {
    this.store = store;
  }

  openAdd() {
    this.data = {
      mode: 'add',
      stage: 'gallery',
      gallerySearch: '',
      draft: null,
      originalSnapshotJson: '',
      testing: false,
      testResult: null,
      confirmDiscard: false,
    };
  }

  openEdit(account: AgentAccount) {
    const copy = structuredClone(account);
    this.data = {
      mode: 'edit',
      stage: 'form',
      gallerySearch: '',
      draft: copy,
      originalSnapshotJson: JSON.stringify(copy),
      testing: false,
      testResult: null,
      confirmDiscard: false,
    };
  }

  close() {
    this.data = null;
  }

  isDirty(): boolean {
    if (!this.data || this.data.stage !== 'form' || !this.data.draft) return false;
    return JSON.stringify(this.data.draft) !== this.data.originalSnapshotJson;
  }

  requestCancel(): boolean {
    if (!this.data) return true;
    if (this.isDirty() && !this.data.confirmDiscard) {
      this.data.confirmDiscard = true;
      this.store.emit();
      return false;
    }
    this.close();
    this.store.closeModal();
    return true;
  }

  chooseProvider(kind: ProviderKind) {
    if (!this.data) return;
    const draft = makeDraftFromKind(kind);
    this.data.draft = draft;
    this.data.originalSnapshotJson = JSON.stringify(draft);
    this.data.stage = 'form';
    this.data.testResult = null;
    this.data.confirmDiscard = false;
    this.store.emit();
  }

  chooseTemplate(templateId: string) {
    const tmpl = getAgentTemplate(templateId);
    if (!this.data || !tmpl) return;
    const draft = makeDraftFromTemplate(tmpl);
    this.data.draft = draft;
    this.data.originalSnapshotJson = JSON.stringify(draft);
    this.data.stage = 'form';
    this.data.testResult = null;
    this.data.confirmDiscard = false;
    this.store.emit();
  }

  backToGallery() {
    if (!this.data || this.data.mode !== 'add') return;
    this.data.stage = 'gallery';
    this.data.draft = null;
    this.data.testResult = null;
    this.data.confirmDiscard = false;
    this.store.emit();
  }

  canSave(): boolean {
    const d = this.data?.draft;
    if (!d) return false;
    if (!d.name.trim()) return false;
    const id = getAccountIdentity(d);
    if (id.isManuallyTracked && d.manualWindows.length === 0) return false;
    return true;
  }

  async runTestConnection() {
    if (!this.data?.draft || this.data.testing) return;
    this.data.testing = true;
    this.data.testResult = null;
    this.store.emit();
    try {
      this.data.testResult = await ipc.testConnection(this.data.draft);
    } catch (err) {
      this.data.testResult = {
        ok: false,
        checkedAt: new Date().toISOString(),
        windows: [],
        errorMessage: String(err),
      };
    } finally {
      if (this.data) this.data.testing = false;
      this.store.emit();
    }
  }

  async save() {
    if (!this.data?.draft || !this.canSave()) return;
    const account = structuredClone(this.data.draft);
    account.name = account.name.trim();
    const isNew = this.data.mode === 'add';
    this.close();
    await this.store.saveAccount(account, isNew);
    this.store.showToast(isNew ? `Added ${account.name}` : `Saved ${account.name}`, 'success');
  }

  renderHtml(state: UIState): string {
    if (!this.data) return '';
    if (this.data.stage === 'gallery') {
      return this.renderGalleryHtml(state);
    }
    return this.renderFormHtml(state);
  }

  renderGalleryGridHtml(state: UIState): string {
    if (!this.data) return '';
    const q = foldSearch(this.data.gallerySearch);
    const detectionByKind = new Map(
      (state.detections ?? []).filter((d) => d.kind).map((d) => [d.kind!, d])
    );
    const detectionByTemplate = new Map(
      (state.detections ?? []).filter((d) => d.templateId).map((d) => [d.templateId!, d])
    );

    const autoProviders = PROVIDER_CATALOG.filter(
      (p) => !p.isManuallyTracked && p.kind !== 'manual'
    ).filter((p) => !q || foldSearch(`${p.displayName} ${p.vendor} ${p.summary}`).includes(q));

    const geminiProvider = PROVIDER_CATALOG.find((p) => p.kind === 'geminiApp');
    const matchGemini =
      geminiProvider &&
      (!q ||
        foldSearch(
          `${geminiProvider.displayName} ${geminiProvider.vendor} ${geminiProvider.summary}`
        ).includes(q));

    const matchingTemplates = AGENT_TEMPLATES.filter(
      (t) => !q || foldSearch(`${t.displayName} ${t.vendor} ${t.summary}`).includes(q)
    );

    const customProvider = PROVIDER_CATALOG.find((p) => p.kind === 'manual')!;
    const matchCustom =
      !q ||
      foldSearch(
        `${customProvider.displayName} ${customProvider.vendor} ${customProvider.summary}`
      ).includes(q);

    const hostLabel = state.platform.os === 'macos' ? 'this Mac' : 'this machine';

    const autoTiles = autoProviders
      .map((p) => {
        const det = detectionByKind.get(p.kind);
        const badgeHtml = det?.isDetected
          ? `<div class="gallery-badge gallery-badge--found">${uiIcon('checkCircle', 13)}<span>Detected on ${hostLabel}</span></div>`
          : `<div class="gallery-badge gallery-badge--muted">Not found</div>`;
        return `<button type="button" class="gallery-tile" data-editor-pick-kind="${escapeHtml(p.kind)}">
          <span class="gallery-tile-icon">${renderProviderIcon({ kind: p.kind, size: 36 })}</span>
          <div class="gallery-tile-body">
            <div class="gallery-tile-title">${escapeHtml(p.displayName)}</div>
            <div class="gallery-tile-vendor">${escapeHtml(p.vendor)}</div>
            <div class="gallery-tile-windows">${escapeHtml(p.windowSummary)}</div>
            ${badgeHtml}
          </div>
        </button>`;
      })
      .join('');

    const manualTiles = [
      matchGemini && geminiProvider
        ? (() => {
            const det = detectionByKind.get('geminiApp');
            const badge = det?.isDetected
              ? `<div class="gallery-badge gallery-badge--found">${uiIcon('checkCircle', 13)}<span>Detected on ${hostLabel}</span></div>`
              : '';
            return `<button type="button" class="gallery-tile" data-editor-pick-kind="geminiApp">
              <span class="gallery-tile-icon">${renderProviderIcon({ kind: 'geminiApp', size: 36 })}</span>
              <div class="gallery-tile-body">
                <div class="gallery-tile-title">${escapeHtml(geminiProvider.displayName)}</div>
                <div class="gallery-tile-vendor">${escapeHtml(geminiProvider.vendor)}</div>
                <div class="gallery-tile-windows">${escapeHtml(geminiProvider.windowSummary)}</div>
                ${badge}
              </div>
            </button>`;
          })()
        : '',
      ...matchingTemplates.map((t) => {
        const det = detectionByTemplate.get(t.id);
        const badge = det?.isDetected
          ? `<div class="gallery-badge gallery-badge--found">${uiIcon('checkCircle', 13)}<span>Detected on ${hostLabel}</span></div>`
          : '';
        return `<button type="button" class="gallery-tile" data-editor-pick-template="${escapeHtml(t.id)}">
          <span class="gallery-tile-icon">${renderProviderIcon({ kind: 'manual', templateId: t.id, size: 36 })}</span>
          <div class="gallery-tile-body">
            <div class="gallery-tile-title">${escapeHtml(t.displayName)}</div>
            <div class="gallery-tile-vendor">${escapeHtml(t.vendor)}</div>
            <div class="gallery-tile-windows">${escapeHtml(t.summary)}</div>
            ${badge}
          </div>
        </button>`;
      }),
    ]
      .filter(Boolean)
      .join('');

    const customTile = matchCustom
      ? `<button type="button" class="gallery-tile" data-editor-pick-kind="manual">
          <span class="gallery-tile-icon">${renderProviderIcon({ kind: 'manual', size: 36 })}</span>
          <div class="gallery-tile-body">
            <div class="gallery-tile-title">${escapeHtml(customProvider.displayName)}</div>
            <div class="gallery-tile-vendor">${escapeHtml(customProvider.vendor)}</div>
            <div class="gallery-tile-windows">${escapeHtml(customProvider.windowSummary)}</div>
          </div>
        </button>`
      : '';

    if (!autoTiles && !manualTiles && !customTile) {
      return `<div class="gallery-empty">No agents match “${escapeHtml(this.data.gallerySearch)}”.</div>`;
    }

    return `${
      autoTiles
        ? `<div class="gallery-section">
            <div class="gallery-section-title">Read automatically</div>
            <div class="gallery-grid">${autoTiles}</div>
          </div>`
        : ''
    }
    ${
      manualTiles
        ? `<div class="gallery-section">
            <div class="gallery-section-title">Tracked by hand</div>
            <div class="gallery-grid">${manualTiles}</div>
          </div>`
        : ''
    }
    ${
      customTile
        ? `<div class="gallery-section">
            <div class="gallery-section-title">Custom Agent</div>
            <div class="gallery-grid">${customTile}</div>
          </div>`
        : ''
    }`;
  }

  private renderGalleryHtml(state: UIState): string {
    const hostLabel = state.platform.os === 'macos' ? 'This Mac' : 'This Machine';
    return `<div class="modal-backdrop" data-modal-backdrop="1">
      <div class="modal modal--gallery" role="dialog" aria-modal="true" aria-labelledby="gallery-title">
        <div class="modal-header">
          <div>
            <h2 id="gallery-title" class="modal-title">Add Agent</h2>
            <p class="modal-subtitle">Choose an agent to track.</p>
          </div>
        </div>
        <div class="gallery-search-wrap">
          <span class="sidebar-search-icon">${uiIcon('search', 14)}</span>
          <input
            type="text"
            id="gallery-search-input"
            class="gallery-search-input"
            placeholder="Search Agents"
            value="${escapeHtml(this.data?.gallerySearch ?? '')}"
            autocomplete="off"
            spellcheck="false"
            aria-label="Search Agents"
          />
        </div>
        <div id="gallery-scroll-body" class="modal-body gallery-scroll">
          ${this.renderGalleryGridHtml(state)}
        </div>
        <div class="modal-footer">
          <button type="button" class="btn btn-subtle" data-action="open-scan">Scan ${hostLabel}</button>
          <button type="button" class="btn btn-subtle" data-editor-cancel="1">Cancel</button>
        </div>
      </div>
    </div>`;
  }

  private renderFormHtml(state: UIState): string {
    const data = this.data!;
    const draft = data.draft!;
    const identity = getAccountIdentity(draft);
    const desc = getProviderDescriptor(draft.provider);
    const isSymbolMode = Boolean(draft.symbolName?.trim());
    const defaultTint = getAgentTemplate(draft.settings?.templateID)?.tintHex ?? desc.tintHex;

    const symbolGridHtml = isSymbolMode
      ? `<div class="symbol-grid">
          ${EDITOR_SYMBOLS.map((sym) => {
            const active = draft.symbolName === sym.name;
            return `<button
              type="button"
              class="symbol-cell${active ? ' is-selected' : ''}"
              data-editor-symbol="${escapeHtml(sym.name)}"
              title="${escapeHtml(sym.title)}"
              aria-label="${escapeHtml(sym.title)}"
            >${renderSymbolGlyphSvg(sym.name, 'currentColor', 18)}</button>`;
          }).join('')}
        </div>`
      : '';

    const swatchesHtml = `<div class="tint-swatches">
      <button
        type="button"
        class="tint-swatch${!draft.tintHex ? ' is-selected' : ''}"
        data-editor-tint=""
        title="Provider default"
        aria-label="Provider default"
      ><span class="tint-swatch-dot" style="background:${escapeHtml(defaultTint)}"></span></button>
      ${EDITOR_TINTS.map((t) => {
        const active = draft.tintHex?.toUpperCase() === t.hex;
        return `<button
          type="button"
          class="tint-swatch${active ? ' is-selected' : ''}"
          data-editor-tint="${escapeHtml(t.hex)}"
          title="${escapeHtml(t.title)}"
          aria-label="${escapeHtml(t.title)}"
        ><span class="tint-swatch-dot" style="background:${escapeHtml(t.hex)}"></span></button>`;
      }).join('')}
    </div>`;

    const manualWindowsHtml = identity.isManuallyTracked
      ? `<section class="form-group">
          <div class="form-group-header">
            <span class="form-group-title">Windows</span>
            <button type="button" class="btn btn-subtle btn-xs" data-editor-add-window="1">${uiIcon('plus', 12)} Add Window</button>
          </div>
          <div class="form-card manual-windows-list">
            ${draft.manualWindows
              .map((mw, idx) => {
                const lengthKey =
                  mw.kind === 'fiveHour'
                    ? 'fiveHour'
                    : mw.kind === 'daily'
                      ? 'daily'
                      : mw.kind === 'weekly'
                        ? 'weekly'
                        : mw.kind === 'monthly'
                          ? 'monthly'
                          : 'custom';
                const customHours = Math.max(1, Math.round(mw.periodSeconds / 3600));
                const entered = manualWindowHasEntered(mw);
                return `<div class="manual-win-editor" data-mw-index="${idx}">
                  <div class="form-row">
                    <label class="form-label">Title</label>
                    <input type="text" class="form-input" data-mw-field="title" data-mw-idx="${idx}" value="${escapeHtml(mw.title)}" placeholder="Window" />
                  </div>
                  <div class="form-row">
                    <label class="form-label">Length</label>
                    <select class="form-select" data-mw-field="length" data-mw-idx="${idx}">
                      <option value="fiveHour"${lengthKey === 'fiveHour' ? ' selected' : ''}>5 hours</option>
                      <option value="daily"${lengthKey === 'daily' ? ' selected' : ''}>1 day</option>
                      <option value="weekly"${lengthKey === 'weekly' ? ' selected' : ''}>7 days</option>
                      <option value="monthly"${lengthKey === 'monthly' ? ' selected' : ''}>30 days / Monthly</option>
                      <option value="custom"${lengthKey === 'custom' ? ' selected' : ''}>Custom</option>
                    </select>
                  </div>
                  ${
                    lengthKey === 'custom'
                      ? `<div class="form-row">
                          <label class="form-label">Hours (1–8760)</label>
                          <input type="number" min="1" max="8760" class="form-input" data-mw-field="customHours" data-mw-idx="${idx}" value="${customHours}" />
                        </div>`
                      : ''
                  }
                  ${
                    lengthKey === 'monthly'
                      ? `<div class="form-row">
                          <label class="form-label">Resets</label>
                          <select class="form-select" data-mw-field="monthlyMode" data-mw-idx="${idx}">
                            <option value="calendar"${mw.followsCalendarMonth ? ' selected' : ''}>On the same day each month</option>
                            <option value="rolling"${!mw.followsCalendarMonth ? ' selected' : ''}>Every 30 days</option>
                          </select>
                        </div>`
                      : ''
                  }
                  <div class="form-row">
                    <label class="form-label">Used</label>
                    <div class="slider-wrap">
                      <input type="range" min="0" max="100" step="1" class="form-slider" data-mw-field="usedPercent" data-mw-idx="${idx}" value="${Math.round(mw.usedPercent)}" />
                      <span class="slider-val tabular-nums" data-mw-val-display="${idx}">${entered ? `${Math.round(mw.usedPercent)}%` : '—'}</span>
                    </div>
                  </div>
                  <div class="form-row">
                    <label class="form-label">${mw.scheduleIsPlaceholder ? 'Resets — check date' : 'Next reset'}</label>
                    <input type="datetime-local" class="form-input" data-mw-field="anchor" data-mw-idx="${idx}" value="${escapeHtml(toLocalDateTimeInput(mw.anchor))}" />
                  </div>
                  <div class="manual-win-actions">
                    <button type="button" class="btn btn-danger-ghost btn-xs" data-editor-remove-window="${idx}" ${draft.manualWindows.length <= 1 ? 'disabled' : ''}>Remove Window</button>
                  </div>
                </div>`;
              })
              .join('')}
          </div>
          ${
            identity.usagePageUrl
              ? `<div class="form-footer-row">
                  <button type="button" class="btn btn-subtle btn-xs" data-action="open-url" data-url="${escapeHtml(identity.usagePageUrl)}">${uiIcon('external', 13)} Open Usage Limits</button>
                </div>`
              : ''
          }
          <p class="form-note">${escapeHtml(identity.windowsNote)}</p>
        </section>`
      : '';

    const dataSourceHtml = !identity.isManuallyTracked
      ? `<section class="form-group">
          <div class="form-group-title">Data Source</div>
          <div class="form-card">
            <p class="form-note form-note--inset">${escapeHtml(desc.dataSourceNote)}</p>
            ${desc.settingsFields
              .map(
                (field) => `<div class="form-field-block">
                  <div class="form-row">
                    <label class="form-label">${escapeHtml(field.label)}</label>
                    <input
                      type="text"
                      class="form-input"
                      data-editor-setting="${escapeHtml(field.key)}"
                      placeholder="${escapeHtml(field.placeholder)}"
                      value="${escapeHtml(draft.settings[field.key] ?? '')}"
                      title="${escapeHtml(field.help)}"
                    />
                  </div>
                  <div class="form-field-help">${escapeHtml(field.help)}</div>
                </div>`
              )
              .join('')}
            <div class="test-conn-row">
              <button type="button" class="btn btn-subtle" data-editor-test-conn="1" ${data.testing ? 'disabled' : ''}>
                ${data.testing ? `<span class="spinner"></span> Testing…` : 'Test Connection'}
              </button>
              ${this.renderTestResultHtml(data.testResult, state)}
            </div>
          </div>
        </section>`
      : '';

    const discardGuardHtml = data.confirmDiscard
      ? `<div class="inline-confirm-bar" role="alert">
          <span>Discard unsaved changes?</span>
          <div class="inline-confirm-actions">
            <button type="button" class="btn btn-subtle btn-xs" data-editor-keep-editing="1">Keep Editing</button>
            <button type="button" class="btn btn-danger btn-xs" data-editor-discard="1">Discard</button>
          </div>
        </div>`
      : '';

    return `<div class="modal-backdrop" data-modal-backdrop="1">
      <div class="modal modal--editor" role="dialog" aria-modal="true" aria-labelledby="editor-title">
        <div class="modal-header modal-header--row">
          <div class="modal-header-left">
            ${
              data.mode === 'add'
                ? `<button type="button" class="icon-btn" data-editor-back="1" title="Back to gallery" aria-label="Back">${uiIcon('back', 16)}</button>`
                : ''
            }
            <h2 id="editor-title" class="modal-title">${data.mode === 'add' ? 'Add Agent' : 'Edit Agent'}</h2>
          </div>
          <button type="button" class="icon-btn" data-editor-cancel="1" aria-label="Close">${uiIcon('close', 16)}</button>
        </div>
        ${discardGuardHtml}
        <div class="modal-body editor-form-body">
          <section class="form-group">
            <div class="form-group-title">Agent</div>
            <div class="form-card">
              <div class="form-row">
                <label class="form-label" for="editor-name-input">Name</label>
                <input
                  type="text"
                  id="editor-name-input"
                  class="form-input"
                  data-editor-name="1"
                  value="${escapeHtml(draft.name)}"
                  placeholder="${escapeHtml(identity.displayName)}"
                  autocomplete="off"
                />
              </div>
              <div class="form-row">
                <label class="form-label" for="editor-enabled-toggle">Track this agent</label>
                <label class="switch">
                  <input type="checkbox" id="editor-enabled-toggle" data-editor-enabled="1"${draft.isEnabled ? ' checked' : ''} />
                  <span class="switch-track"></span>
                </label>
              </div>
            </div>
          </section>

          <section class="form-group">
            <div class="form-group-title">Appearance</div>
            <div class="form-card">
              <div class="appearance-preview" id="editor-icon-preview">${renderAccountIcon(draft, 56)}</div>
              <div class="form-row">
                <span class="form-label">Icon</span>
                <div class="segmented" role="radiogroup" aria-label="Icon source">
                  <button type="button" class="segmented-btn${!isSymbolMode ? ' is-active' : ''}" data-editor-icon-source="app">App icon</button>
                  <button type="button" class="segmented-btn${isSymbolMode ? ' is-active' : ''}" data-editor-icon-source="symbol">Symbol</button>
                </div>
              </div>
              ${symbolGridHtml}
              <div class="form-row form-row--wrap">
                <span class="form-label">Tint</span>
                ${swatchesHtml}
              </div>
            </div>
          </section>

          ${manualWindowsHtml}
          ${dataSourceHtml}

          <section class="form-group">
            <div class="form-group-title">Notes</div>
            <div class="form-card">
              <textarea
                class="form-textarea"
                rows="3"
                data-editor-notes="1"
                placeholder="Optional personal notes…"
              >${escapeHtml(draft.notes)}</textarea>
            </div>
          </section>
        </div>
        <div class="modal-footer">
          <div>
            ${
              data.mode === 'edit'
                ? `<button type="button" class="btn btn-danger-ghost" data-action="confirm-delete" data-account-id="${escapeHtml(draft.id)}">Delete Agent…</button>`
                : ''
            }
          </div>
          <div class="modal-footer-right">
            <button type="button" class="btn btn-subtle" data-editor-cancel="1">Cancel</button>
            <button type="button" class="btn btn-primary" id="editor-save-btn" data-editor-save="1"${this.canSave() ? '' : ' disabled'}>${data.mode === 'add' ? 'Add Agent' : 'Save'}</button>
          </div>
        </div>
      </div>
    </div>`;
  }

  private renderTestResultHtml(result: TestConnectionResult | null, state: UIState): string {
    if (!result) return '';
    const checked = formatClockTime(new Date(result.checkedAt), state.settings.clockFormat);
    if (result.ok) {
      const lines =
        result.windows.length > 0
          ? result.windows
              .map(
                (w) =>
                  `${w.title} — ${formatPercent(1 - w.usedFraction)} left · ${formatResetLine(w, new Date())}`
              )
              .join(' • ')
          : 'Connected (no active windows reported)';
      return `<div class="test-result test-result--ok">
        <span class="test-result-icon">${uiIcon('checkCircle', 15)}</span>
        <div>
          <div class="test-result-head">Checked at ${escapeHtml(checked)}${result.planName ? ` · ${escapeHtml(result.planName)}` : ''}</div>
          <div class="test-result-detail">${escapeHtml(lines)}</div>
        </div>
      </div>`;
    }
    return `<div class="test-result test-result--err">
      <span class="test-result-icon">${uiIcon('warning', 15)}</span>
      <div>
        <div class="test-result-head">Checked at ${escapeHtml(checked)} — ${escapeHtml(result.errorMessage || 'Connection failed')}</div>
        ${result.signInHint ? `<div class="test-result-detail">${escapeHtml(result.signInHint)}</div>` : ''}
      </div>
    </div>`;
  }

  updateDraftField(el: HTMLElement) {
    if (!this.data?.draft) return;
    const draft = this.data.draft;
    if (el.hasAttribute('data-editor-name') && el instanceof HTMLInputElement) {
      draft.name = el.value;
      const saveBtn = document.getElementById('editor-save-btn') as HTMLButtonElement | null;
      if (saveBtn) saveBtn.disabled = !this.canSave();
      return;
    }
    if (el.hasAttribute('data-editor-enabled') && el instanceof HTMLInputElement) {
      draft.isEnabled = el.checked;
      return;
    }
    if (el.hasAttribute('data-editor-notes') && el instanceof HTMLTextAreaElement) {
      draft.notes = el.value;
      return;
    }
    const settingKey = el.getAttribute('data-editor-setting');
    if (settingKey && el instanceof HTMLInputElement) {
      if (el.value.trim()) {
        draft.settings[settingKey] = el.value;
      } else {
        delete draft.settings[settingKey];
      }
      return;
    }

    const mwField = el.getAttribute('data-mw-field');
    const mwIdx = Number(el.getAttribute('data-mw-idx'));
    if (mwField && Number.isInteger(mwIdx) && draft.manualWindows[mwIdx]) {
      const mw = draft.manualWindows[mwIdx];
      if (mwField === 'title' && el instanceof HTMLInputElement) {
        mw.title = el.value;
      } else if (mwField === 'length' && el instanceof HTMLSelectElement) {
        const map: Record<string, { kind: WindowKind; sec: number; cal: boolean }> = {
          fiveHour: { kind: 'fiveHour', sec: 5 * 3600, cal: false },
          daily: { kind: 'daily', sec: 86_400, cal: false },
          weekly: { kind: 'weekly', sec: 7 * 86_400, cal: false },
          monthly: { kind: 'monthly', sec: 30 * 86_400, cal: true },
          custom: { kind: 'custom', sec: 12 * 3600, cal: false },
        };
        const chosen = map[el.value];
        if (chosen) {
          mw.kind = chosen.kind;
          mw.periodSeconds = chosen.sec;
          mw.followsCalendarMonth = chosen.cal;
          this.store.emit();
        }
      } else if (mwField === 'customHours' && el instanceof HTMLInputElement) {
        const hrs = Math.max(1, Math.min(8760, Math.round(Number(el.value) || 1)));
        mw.periodSeconds = hrs * 3600;
      } else if (mwField === 'monthlyMode' && el instanceof HTMLSelectElement) {
        mw.followsCalendarMonth = el.value === 'calendar';
      } else if (mwField === 'usedPercent' && el instanceof HTMLInputElement) {
        mw.usedPercent = Number(el.value);
        mw.usedUpdatedAt = new Date().toISOString();
        const label = document.querySelector(`[data-mw-val-display="${mwIdx}"]`);
        if (label) label.textContent = `${Math.round(mw.usedPercent)}%`;
      } else if (mwField === 'anchor' && el instanceof HTMLInputElement) {
        mw.anchor = fromLocalDateTimeInput(el.value, mw.anchor);
        mw.scheduleIsPlaceholder = false;
      }
    }
  }

  addManualWindow() {
    if (!this.data?.draft) return;
    this.data.draft.manualWindows.push({
      id: crypto.randomUUID().toUpperCase(),
      title: 'Window',
      kind: 'daily',
      periodSeconds: 86_400,
      anchor: new Date(Date.now() + 86_400 * 1000).toISOString(),
      usedPercent: 0,
      usedUpdatedAt: NEVER_ENTERED,
      followsCalendarMonth: false,
      scheduleIsPlaceholder: true,
    });
    this.store.emit();
  }

  removeManualWindow(idx: number) {
    if (!this.data?.draft || this.data.draft.manualWindows.length <= 1) return;
    this.data.draft.manualWindows.splice(idx, 1);
    this.store.emit();
  }
}

export function renderScanAgentsModalHtml(state: UIState): string {
  const hostLabel = state.platform.os === 'macos' ? 'this Mac' : 'this machine';
  const detections = state.detections;
  const available = (detections ?? []).filter((d) => d.isDetected && !d.alreadyTracked);

  let bodyHtml = '';
  if (detections == null) {
    bodyHtml = `<div class="scan-loading"><span class="spinner"></span><span>Looking for agents on ${hostLabel}…</span></div>`;
  } else if (available.length === 0) {
    bodyHtml = `<div class="scan-empty">
      <div class="scan-empty-icon">${uiIcon('checkCircle', 32)}</div>
      <p>Every agent Cupo recognizes on ${hostLabel} is already tracked.</p>
    </div>`;
  } else {
    bodyHtml = `<p class="modal-subtitle" style="margin-bottom:12px;">Found ${available.length} untracked ${available.length === 1 ? 'agent' : 'agents'} ready to add:</p>
      <div class="scan-list">
        ${available
          .map((d, i) => {
            const icon = d.templateId
              ? renderProviderIcon({ kind: 'manual', templateId: d.templateId, size: 28 })
              : renderProviderIcon({ kind: d.kind ?? 'manual', size: 28 });
            return `<label class="scan-row">
              <input type="checkbox" class="scan-checkbox" data-scan-idx="${i}" data-scan-kind="${escapeHtml(d.kind ?? '')}" data-scan-template="${escapeHtml(d.templateId ?? '')}" checked />
              <span class="scan-row-icon">${icon}</span>
              <span class="scan-row-text">
                <span class="scan-row-name">${escapeHtml(d.displayName)}</span>
                <span class="scan-row-sub">${escapeHtml(d.summary)}</span>
              </span>
            </label>`;
          })
          .join('')}
      </div>`;
  }

  return `<div class="modal-backdrop" data-modal-backdrop="1">
    <div class="modal modal--sm" role="dialog" aria-modal="true" aria-labelledby="scan-title">
      <div class="modal-header modal-header--row">
        <h2 id="scan-title" class="modal-title">Agents on ${state.platform.os === 'macos' ? 'This Mac' : 'This Machine'}</h2>
        <button type="button" class="icon-btn" data-action="close-modal" aria-label="Close">${uiIcon('close', 16)}</button>
      </div>
      <div class="modal-body">${bodyHtml}</div>
      <div class="modal-footer modal-footer--end">
        <button type="button" class="btn btn-subtle" data-action="close-modal">${available.length > 0 ? 'Cancel' : 'Done'}</button>
        ${
          available.length > 0
            ? `<button type="button" class="btn btn-primary" data-action="add-scanned-agents">Add Selected</button>`
            : ''
        }
      </div>
    </div>
  </div>`;
}

export function renderAttentionModalHtml(state: UIState): string {
  const summary = computeOverviewSummary(state.accounts, state.snapshots, state.now);
  return `<div class="modal-backdrop" data-modal-backdrop="1">
    <div class="modal modal--sm" role="dialog" aria-modal="true" aria-labelledby="attention-title">
      <div class="modal-header modal-header--row">
        <h2 id="attention-title" class="modal-title">Need Attention</h2>
        <button type="button" class="icon-btn" data-action="close-modal" aria-label="Close">${uiIcon('close', 16)}</button>
      </div>
      <div class="modal-body">
        ${
          summary.attentionItems.length === 0
            ? `<p class="modal-subtitle">Every enabled agent is healthy.</p>`
            : `<div class="attention-list">
                ${summary.attentionItems
                  .map((item) => {
                    const acc = state.accounts.find((a) => a.id === item.accountId);
                    return `<button type="button" class="attention-row" data-attention-select="${escapeHtml(item.accountId)}">
                      ${acc ? `<span class="attention-row-icon">${renderAccountIcon(acc, 24)}</span>` : ''}
                      <span class="attention-row-body">
                        <span class="attention-row-name">${escapeHtml(item.accountName)}${item.windowTitle ? ` · ${escapeHtml(item.windowTitle)}` : ''}</span>
                        <span class="attention-row-reason">${escapeHtml(item.reason)}</span>
                      </span>
                    </button>`;
                  })
                  .join('')}
              </div>`
        }
      </div>
      <div class="modal-footer modal-footer--end">
        <button type="button" class="btn btn-subtle" data-action="close-modal">Done</button>
      </div>
    </div>
  </div>`;
}

export function renderConfirmDeleteModalHtml(state: UIState, accountId: string): string {
  const acc = state.accounts.find((a) => a.id === accountId);
  if (!acc) return '';
  return `<div class="modal-backdrop" data-modal-backdrop="1">
    <div class="modal modal--xs" role="alertdialog" aria-modal="true" aria-labelledby="del-title">
      <div class="modal-header">
        <h2 id="del-title" class="modal-title">Delete “${escapeHtml(acc.name)}”?</h2>
      </div>
      <div class="modal-body">
        <p class="modal-body-text">Its usage history will be removed. Your sign-in for the agent itself is not affected.</p>
      </div>
      <div class="modal-footer modal-footer--end">
        <button type="button" class="btn btn-subtle" data-action="close-modal">Cancel</button>
        <button type="button" class="btn btn-danger" data-action="execute-delete" data-account-id="${escapeHtml(acc.id)}">Delete</button>
      </div>
    </div>
  </div>`;
}
