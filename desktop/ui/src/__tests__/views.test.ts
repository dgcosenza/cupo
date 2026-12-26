import { describe, expect, it } from 'vitest';
import { PROVIDER_CATALOG, AGENT_TEMPLATES } from '../catalog';
import { DemoBackend } from '../demo';
import { META_MUSE_PATHS, renderProviderIcon, XAI_GROK_PATHS } from '../icons';
import { normalizeStatus } from '../ipc';
import { CupoStore } from '../store';
import { renderDetailHtml } from '../views/detail';
import { EditorController, renderAttentionModalHtml, renderScanAgentsModalHtml } from '../views/editor';
import { renderOverviewHtml } from '../views/overview';
import { renderPopoverHtml } from '../views/popover';
import { renderAIRewireButtonHtml } from '../views/rewire';
import { renderSettingsModalHtml } from '../views/settings';
import { renderSidebarListHtml } from '../views/sidebar';
import { renderUpdateUsageModalHtml } from '../views/updateUsage';

async function makeSeededStore(): Promise<CupoStore> {
  const s = new CupoStore();
  const demo = new DemoBackend();
  s.applyPayload(demo.getState());
  for (const acc of s.state.accounts) {
    s.state.historyCache[acc.id] = demo.getHistory(acc.id);
  }
  s.state.aiRewire = demo.getAIRewireStatus();
  return s;
}

describe('Views & Popover rendering parity', () => {
  it('renders Popover view with enabled agents only, horizontal bars, error banner, and footer', async () => {
    const store = await makeSeededStore();
    const html = renderPopoverHtml(store.state);
    const div = document.createElement('div');
    div.innerHTML = html;

    expect(div.querySelector('.popover-title')?.textContent).toBe('Cupo');
    // 12 enabled agents (Grok Build — Personal is paused and excluded from popover)
    const blocks = div.querySelectorAll('.popover-agent-block');
    expect(blocks.length).toBe(12);
    expect(html).not.toContain('Grok Build — Personal');
    expect(html).toContain('Demo mode: the agent did not answer in time.');
    expect(html).toContain('Next reset:');
    expect(html).toContain('Settings…');
    expect(html).toContain('Quit Cupo');
    expect(div.querySelectorAll('.usage-bar').length).toBeGreaterThan(10);
    // Popover bars always use severity colors (even in remaining mode) and numbers stay primary text.
    expect(html).toContain('background:#30d158;');
    expect(html).toContain('background:#ffd60a;');
    expect(html).toContain('background:#ff9f0a;');
    expect(html).toContain('background:#ff453a;');
    expect(div.querySelector('.popover-win-num')?.getAttribute('style')).toBeNull();
  });

  it('renders Overview with 3 KPI cards, 13 agent cards, Antigravity tall layout, and storage warning', async () => {
    const store = await makeSeededStore();
    store.state.storageWarning = 'Could not save your agents.';
    const html = renderOverviewHtml(store.state);
    const div = document.createElement('div');
    div.innerHTML = html;

    expect(div.querySelector('.storage-warning-banner')?.textContent).toContain(
      'Could not save your agents.'
    );
    expect(div.querySelectorAll('.kpi-card').length).toBe(3);
    expect(div.querySelectorAll('.agent-card').length).toBe(13);
    expect(div.querySelectorAll('.agent-card--tall').length).toBe(1);
    expect(div.querySelectorAll('.agent-card.is-paused').length).toBe(1);
    expect(html).toContain('12 agents');
    expect(html).toContain('58%');
  });

  it('renders Agent Detail with 108px rings, elapsed bar, token breakdown, history chart, and editable notes', async () => {
    const store = await makeSeededStore();
    const claudeId = 'CA5E0000-0000-4000-8000-000000000001';
    const html = renderDetailHtml(store.state, claudeId);
    const div = document.createElement('div');
    div.innerHTML = html;

    expect(div.querySelector('.detail-title')?.textContent).toBe('Claude Code');
    expect(html).toContain('Open Usage Page');
    expect(html).toContain('42% used · 58% left');
    expect(html).toContain('of the window has elapsed');
    expect(html).toContain('Tokens on this machine');
    expect(html).toContain('Re-read from cache');
    expect(html).toContain('3.09B');
    expect(html).toContain('Even pace to reset');
    expect(div.querySelector('#detail-notes-textarea')).not.toBeNull();
  });

  it('renders Sidebar search filter and disables drag-and-drop while filtering', async () => {
    const store = await makeSeededStore();
    const unfiltered = renderSidebarListHtml(store.state);
    expect(unfiltered).toContain('draggable="true"');

    store.state.searchQuery = 'anthropic';
    const filtered = renderSidebarListHtml(store.state);
    const div = document.createElement('div');
    div.innerHTML = filtered;
    expect(div.querySelectorAll('.sidebar-agent-row').length).toBe(2);
    expect(filtered).toContain('draggable="false"');
  });

  it('renders all 5 Settings tabs including Omarchy theme selector, Waybar snippet, and AI-Rewire Hermes panel', async () => {
    const store = await makeSeededStore();
    store.state.settings.appearance = 'omarchy';

    const genHtml = renderSettingsModalHtml(store.state, 'general');
    expect(genHtml).toContain('Omarchy (Dynamic)');
    expect(genHtml).toContain('Tokyo Night');

    const trayHtml = renderSettingsModalHtml(store.state, 'tray');
    expect(trayHtml).toContain('cupo-probe --waybar');

    const notifHtml = renderSettingsModalHtml(store.state, 'notifications');
    expect(notifHtml).toContain('Send Test Notification');

    const privHtml = renderSettingsModalHtml(store.state, 'privacy');
    expect(privHtml).toContain('AI-Rewire (Hermes Shared Brain)');
    expect(privHtml).toContain('21,892 sessions');
    expect(privHtml).toContain('cupo-desktop-design');
    expect(privHtml).toContain('Rebuild Brain');

    const aboutHtml = renderSettingsModalHtml(store.state, 'about');
    expect(aboutHtml).toContain('MIT License');
  });

  it('uses exact official xAI Grok and Meta Muse Code SVG paths and includes full provider + template catalog', () => {
    const grokIcon = renderProviderIcon({ kind: 'grokBuild', size: 32 });
    expect(grokIcon).toContain(XAI_GROK_PATHS[0]);
    expect(grokIcon).toContain(XAI_GROK_PATHS[1]);
    const museIcon = renderProviderIcon({ kind: 'museCode', size: 32 });
    expect(museIcon).toContain(META_MUSE_PATHS[0]);
    expect(museIcon).toContain(META_MUSE_PATHS[1]);
    expect(PROVIDER_CATALOG.length).toBe(45);
    expect(AGENT_TEMPLATES.length).toBe(11);
  });

  it('normalizes Rust/Swift SnapshotStatus variants cleanly', () => {
    expect(normalizeStatus({ ok: {} })).toEqual({ kind: 'ok' });
    expect(normalizeStatus({ failed: { _0: 'Timeout' } })).toEqual({
      kind: 'failed',
      message: 'Timeout',
    });
    expect(normalizeStatus({ needsAuthentication: { _0: 'Expired' } })).toEqual({
      kind: 'needsAuthentication',
      message: 'Expired',
    });
  });

  it('renders Add Agent Gallery, Full Editor Form, Unsaved-Changes Guard, Update Usage, Scan, and Attention modals', async () => {
    const store = await makeSeededStore();
    store.state.detections = new DemoBackend().scanAgents();

    const ed = new EditorController(store);
    ed.openAdd();
    const galleryHtml = ed.renderHtml(store.state);
    expect(galleryHtml).toContain('Read automatically');
    expect(galleryHtml).toContain('Tracked by hand');
    expect(galleryHtml).toContain('Custom Agent');
    expect(galleryHtml).toContain('Detected on this machine');

    ed.chooseProvider('claudeCode');
    const formHtml = ed.renderHtml(store.state);
    expect(formHtml).toContain('Test Connection');
    expect(formHtml).toContain('Track this agent');

    // Dirty check guard on Escape/Cancel
    ed.data!.draft!.name = 'Claude Code Edited';
    expect(ed.isDirty()).toBe(true);
    expect(ed.requestCancel()).toBe(false);
    expect(ed.renderHtml(store.state)).toContain('Discard unsaved changes?');

    // Update Usage sheet for manual Gemini account
    const uuHtml = renderUpdateUsageModalHtml(store.state, 'CA5E0000-0000-4000-8000-000000000011');
    expect(uuHtml).toContain('Update Usage');
    expect(uuHtml).toContain('5-hour window');
    expect(uuHtml).toContain('Weekly');

    // Scan & Attention sheets
    expect(renderScanAgentsModalHtml(store.state)).toContain('GitHub Copilot');
    expect(renderAttentionModalHtml(store.state)).toContain('Need Attention');
  });

  it('paints Overview rings with severity colors in remaining mode and keeps Gemini deduplicated in Add Agent gallery', async () => {
    const store = await makeSeededStore();
    // Mutate Grok Bot to 93% used (7% left) and Antigravity Gemini Weekly to 64% used (36% left)
    const botId = 'CA5E0000-0000-4000-8000-000000000006';
    store.state.snapshots[botId].windows[0].usedFraction = 0.93;
    const antiId = 'CA5E0000-0000-4000-8000-000000000003';
    store.state.snapshots[antiId].windows[1].usedFraction = 0.64;

    const html = renderOverviewHtml(store.state);
    const div = document.createElement('div');
    div.innerHTML = html;

    const botCard = div.querySelector(`[data-card-agent="${botId}"]`)!;
    expect(botCard.innerHTML).toContain('7%');
    expect(botCard.innerHTML).toContain('stroke="#ff453a"');
    expect(botCard.innerHTML).not.toContain('stroke="#30d158"');

    const antiCard = div.querySelector(`[data-card-agent="${antiId}"]`)!;
    expect(antiCard.innerHTML).toContain('36%');
    expect(antiCard.innerHTML).toContain('stroke="#ffd60a"');

    // GeminiApp should appear once in the gallery (under Read automatically)
    const ed = new EditorController(store);
    ed.openAdd();
    const galleryDiv = document.createElement('div');
    galleryDiv.innerHTML = ed.renderHtml(store.state);
    expect(galleryDiv.querySelectorAll('[data-editor-pick-kind="geminiApp"]').length).toBe(1);

    // Live auto-detected Gemini should NOT show "Update Usage…"
    const geminiId = 'CA5E0000-0000-4000-8000-000000000011';
    store.state.snapshots[geminiId].source = 'liveAPI';
    const liveOverview = renderOverviewHtml(store.state);
    const liveDiv = document.createElement('div');
    liveDiv.innerHTML = liveOverview;
    expect(liveDiv.querySelector(`[data-card-agent="${geminiId}"]`)?.innerHTML).not.toContain(
      'Update Usage…'
    );
  });

  it('renders first-class AI-Rewire button in Main Toolbar and Popover with status, spinner, and toast', async () => {
    const store = await makeSeededStore();

    const toolbarReady = renderAIRewireButtonHtml(store.state, 'toolbar');
    expect(toolbarReady).toContain('data-action="ai-rewire-run"');
    expect(toolbarReady).toContain('AI-Rewire');
    expect(toolbarReady).toContain('21,892 sessions');
    expect(toolbarReady).toContain('is-ready');

    const popoverHtml = renderPopoverHtml(store.state);
    expect(popoverHtml).toContain('data-action="ai-rewire-run"');
    expect(popoverHtml).toContain('popover-rewire-btn');

    // Running state shows spinning indicator & disabled button
    store.state.aiRewire = { ...store.state.aiRewire!, running: true };
    const toolbarSpinning = renderAIRewireButtonHtml(store.state, 'toolbar');
    expect(toolbarSpinning).toContain('is-spinning');
    expect(toolbarSpinning).toContain('aria-busy="true"');

    // Unavailable state degrades gracefully
    store.state.aiRewire = { ...store.state.aiRewire!, available: false, running: false };
    const toolbarMissing = renderAIRewireButtonHtml(store.state, 'toolbar');
    expect(toolbarMissing).toContain('Not installed');
    expect(toolbarMissing).toContain('is-missing');

    // Popover renders inline toast when feedback is shown
    store.state.toast = { id: 1, text: 'AI-Rewire synced · 21,892 sessions', tone: 'success' };
    expect(renderPopoverHtml(store.state)).toContain('AI-Rewire synced · 21,892 sessions');
  });

  it('registers Meta Muse Code in Add Agent gallery, Editor settings, and manual-to-live Update Usage transition', async () => {
    const store = await makeSeededStore();
    store.state.detections = new DemoBackend().scanAgents();

    const ed = new EditorController(store);
    ed.openAdd();
    ed.data!.gallerySearch = 'Meta';
    const galleryHtml = ed.renderHtml(store.state);
    expect(galleryHtml).toContain('Muse Code');
    expect(galleryHtml).toContain('data-editor-pick-kind="museCode"');

    ed.chooseProvider('museCode');
    const formHtml = ed.renderHtml(store.state);
    expect(formHtml).toContain('Muse config directory');
    expect(formHtml).toContain('Muse executable');
    expect(formHtml).toContain('Plan (optional)');
    expect(formHtml).toContain('Test Connection');

    // Add a Muse Code account in manual fallback -> offers Update Usage with default 5-hour & Weekly sliders
    const museId = 'CA5E0000-0000-4000-8000-000000000099';
    store.state.accounts.push({
      id: museId,
      name: 'Muse Code',
      provider: 'museCode',
      symbolName: null,
      tintHex: null,
      isEnabled: true,
      notes: '',
      settings: { planName: 'Power' },
      manualWindows: [],
      createdAt: store.state.now.toISOString(),
      sortIndex: 99,
    });
    store.state.snapshots[museId] = {
      accountId: museId,
      fetchedAt: store.state.now.toISOString(),
      lastSuccessAt: store.state.now.toISOString(),
      dataAsOf: null,
      status: { kind: 'ok' },
      source: 'manual',
      planName: 'Power',
      accountLabel: null,
      windows: [
        {
          id: 'five_hour',
          kind: 'fiveHour',
          title: '5-hour window',
          usedFraction: 0,
          resetsAt: null,
          duration: 18000,
          isDisabled: false,
          tokensLeftIsExact: false,
          reading: 'missing',
          note: 'Not entered yet',
        },
      ],
      facts: [],
    };

    const manualOverview = renderOverviewHtml(store.state);
    expect(manualOverview).toContain('Muse Code');
    expect(renderDetailHtml(store.state, museId)).toContain('Update Usage…');
    expect(renderDetailHtml(store.state, museId)).toContain('https://dev.meta.ai');

    const uuHtml = renderUpdateUsageModalHtml(store.state, museId);
    expect(uuHtml).toContain('5-hour window');
    expect(uuHtml).toContain('Weekly');

    // Once upgraded to liveAPI, Update Usage… is hidden automatically
    store.state.snapshots[museId].source = 'liveAPI';
    expect(renderDetailHtml(store.state, museId)).not.toContain('Update Usage…');
  });

  it('sanitizes untrusted account tintHex to block SVG attribute injection XSS', async () => {
    const store = await makeSeededStore();
    const codex = store.state.accounts.find((a) => a.provider === 'codex')!;
    codex.tintHex = '"/><img src=x onerror=alert(1)><rect fill="';
    const html = renderOverviewHtml(store.state);
    expect(html).not.toContain('<img');
    expect(html).not.toContain('onerror=');
  });
});
