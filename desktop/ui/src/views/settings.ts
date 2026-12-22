import { PROVIDER_CATALOG } from '../catalog';
import { renderUsageRingSvg } from '../charts';
import {
  computeMenuBarSummary,
  escapeHtml,
  formatAge,
  formatResetAbsolute,
  parseDate,
} from '../format';
import { renderCupoAppIcon, renderProviderIcon, uiIcon } from '../icons';
import type { SettingsTabId, UIState } from '../store';
import { OMARCHY_PRESETS } from '../theme';

const REFRESH_OPTIONS: Array<[number, string]> = [
  [60, '1 minute'],
  [120, '2 minutes'],
  [300, '5 minutes'],
  [600, '10 minutes'],
  [900, '15 minutes'],
  [1800, '30 minutes'],
];

export const WAYBAR_SNIPPET = `{
  "custom/cupo": {
    "exec": "cupo-probe --waybar",
    "exec-if": "command -v cupo-probe >/dev/null 2>&1",
    "return-type": "json",
    "interval": 60,
    "signal": 12,
    "format": "{}",
    "tooltip": true,
    "on-click": "cupo --toggle-popover",
    "on-click-right": "pkill -RTMIN+12 waybar",
    "on-click-middle": "cupo"
  }
}`;

function renderGeneralTab(state: UIState): string {
  const s = state.settings;
  const sampleDate = new Date();
  sampleDate.setHours(17, 49, 0, 0);
  const liveClockExample = `Resets ${formatResetAbsolute(sampleDate, sampleDate, s.clockFormat)}`;
  const activeOmarchyName = state.omarchyTheme?.name ?? 'Tokyo Night';

  return `<div class="settings-stack">
    <section class="form-group">
      <div class="form-card">
        <div class="form-row">
          <label class="form-label" for="set-refresh">Refresh every</label>
          <select id="set-refresh" class="form-select" data-setting="refreshIntervalSeconds">
            ${REFRESH_OPTIONS.map(
              ([sec, label]) =>
                `<option value="${sec}"${s.refreshIntervalSeconds === sec ? ' selected' : ''}>${label}</option>`
            ).join('')}
          </select>
        </div>
        <div class="form-row">
          <label class="form-label" for="set-display-mode">Show</label>
          <select id="set-display-mode" class="form-select" data-setting="displayMode">
            <option value="remaining"${s.displayMode === 'remaining' ? ' selected' : ''}>Remaining — 78% left</option>
            <option value="used"${s.displayMode === 'used' ? ' selected' : ''}>Used — 22% used</option>
          </select>
        </div>
        <div class="form-row">
          <label class="form-label" for="set-appearance">Appearance</label>
          <select id="set-appearance" class="form-select" data-setting="appearance">
            <option value="system"${s.appearance === 'system' ? ' selected' : ''}>System</option>
            <option value="light"${s.appearance === 'light' ? ' selected' : ''}>Light</option>
            <option value="dark"${s.appearance === 'dark' ? ' selected' : ''}>Dark</option>
            <option value="omarchy"${s.appearance === 'omarchy' ? ' selected' : ''}>Omarchy (Dynamic)</option>
          </select>
        </div>
        ${
          s.appearance === 'omarchy'
            ? `<div class="omarchy-status-box">
                <div class="omarchy-status-header">
                  <span>Active Omarchy palette: <strong>${escapeHtml(activeOmarchyName)}</strong></span>
                  <div class="omarchy-swatches">
                    <span class="omarchy-dot" style="background:var(--bg-canvas)" title="Canvas"></span>
                    <span class="omarchy-dot" style="background:var(--bg-card)" title="Card"></span>
                    <span class="omarchy-dot" style="background:var(--accent)" title="Accent"></span>
                    <span class="omarchy-dot" style="background:var(--sev-normal)" title="Severity Normal"></span>
                  </div>
                </div>
                ${
                  state.isDemo
                    ? `<div class="omarchy-preset-pills">
                        ${Object.entries(OMARCHY_PRESETS)
                          .map(
                            ([key, preset]) =>
                              `<button type="button" class="pill-chip${preset.name === activeOmarchyName ? ' is-active' : ''}" data-action="preview-omarchy" data-omarchy-preset="${escapeHtml(key)}">${escapeHtml(preset.name)}</button>`
                          )
                          .join('')}
                      </div>`
                    : `<div class="form-field-help">Automatically follows ~/.config/omarchy/current/theme while preserving Cupo severity ring legibility.</div>`
                }
              </div>`
            : ''
        }
      </div>
      <p class="form-note">System follows your OS appearance; Omarchy dynamically syncs with your Hyprland / Omarchy theme.</p>
    </section>

    <section class="form-group">
      <div class="form-card">
        <div class="form-row">
          <label class="form-label" for="set-clock">Time format</label>
          <select id="set-clock" class="form-select" data-setting="clockFormat">
            <option value="system"${s.clockFormat === 'system' ? ' selected' : ''}>System default</option>
            <option value="twelveHour"${s.clockFormat === 'twelveHour' ? ' selected' : ''}>12-hour (5:49 PM)</option>
            <option value="twentyFourHour"${s.clockFormat === 'twentyFourHour' ? ' selected' : ''}>24-hour (17:49)</option>
          </select>
        </div>
      </div>
      <p class="form-note tabular-nums">${escapeHtml(liveClockExample)}</p>
    </section>

    <section class="form-group">
      <div class="form-card">
        <div class="form-row">
          <label class="form-label" for="set-login">Open at login</label>
          <label class="switch">
            <input type="checkbox" id="set-login" data-setting-bool="launchAtLogin"${s.launchAtLogin ? ' checked' : ''}${state.isDemo ? ' disabled' : ''} />
            <span class="switch-track"></span>
          </label>
        </div>
        <div class="form-row">
          <label class="form-label" for="set-tray-badge">Show tray badge</label>
          <label class="switch">
            <input type="checkbox" id="set-tray-badge" data-setting-bool="showTrayBadge"${s.showTrayBadge ? ' checked' : ''} />
            <span class="switch-track"></span>
          </label>
        </div>
      </div>
      ${state.isDemo ? `<p class="form-note">Demo mode leaves startup login items unchanged.</p>` : ''}
    </section>

    <section class="form-group">
      <div class="form-card">
        <div class="form-row">
          <button type="button" class="btn btn-danger-ghost" data-action="reset-settings">Reset All Settings…</button>
        </div>
      </div>
      <p class="form-note">Agents, usage history and sign-ins are kept.</p>
    </section>
  </div>`;
}

function renderTrayTab(state: UIState): string {
  const s = state.settings;
  const enabled = state.accounts.filter((a) => a.isEnabled);
  const pinnedExists = enabled.some((a) => a.id === s.menuBarAccountId);
  const summary = computeMenuBarSummary(state.accounts, state.snapshots, s, state.now);

  return `<div class="settings-stack">
    <section class="form-group">
      <div class="form-card">
        <div class="form-row">
          <label class="form-label" for="set-tray-style">Show in tray / Waybar</label>
          <select id="set-tray-style" class="form-select" data-setting="menuBarStyle">
            <option value="iconOnly"${s.menuBarStyle === 'iconOnly' ? ' selected' : ''}>Icon only</option>
            <option value="mostConstrained"${s.menuBarStyle === 'mostConstrained' ? ' selected' : ''}>Most constrained window</option>
            <option value="pinnedAccount"${s.menuBarStyle === 'pinnedAccount' ? ' selected' : ''}>Specific agent</option>
          </select>
        </div>
        ${
          s.menuBarStyle === 'pinnedAccount'
            ? `<div class="form-row">
                <label class="form-label" for="set-tray-agent">Agent</label>
                <select id="set-tray-agent" class="form-select" data-setting="menuBarAccountId"${enabled.length === 0 ? ' disabled' : ''}>
                  <option value=""${!pinnedExists ? ' selected' : ''}>Choose an Agent</option>
                  ${enabled
                    .map(
                      (a) =>
                        `<option value="${escapeHtml(a.id)}"${s.menuBarAccountId === a.id ? ' selected' : ''}>${escapeHtml(a.name)}</option>`
                    )
                    .join('')}
                </select>
              </div>
              ${
                !pinnedExists
                  ? `<div class="form-field-help">Shows the most constrained window until an enabled agent is chosen.</div>`
                  : ''
              }`
            : ''
        }
        <div class="form-row">
          <span class="form-label">Live preview</span>
          <div class="tray-preview-pill">
            ${renderUsageRingSvg({
              fraction: summary.usedFraction ?? 0,
              size: 16,
              lineWidth: 2.6,
              isUnknown: summary.usedFraction == null,
              useSeverityColor: true,
            })}
            ${summary.text ? `<span class="tabular-nums">${escapeHtml(summary.text)}</span>` : ''}
          </div>
        </div>
      </div>
    </section>

    <section class="form-group">
      <div class="form-group-header">
        <span class="form-group-title">Hyprland / Waybar Quick Snippet</span>
        <button type="button" class="btn btn-subtle btn-xs" data-action="copy-waybar">${uiIcon('copy', 12)} Copy JSONC</button>
      </div>
      <div class="form-card">
        <pre class="code-snippet"><code>${escapeHtml(WAYBAR_SNIPPET)}</code></pre>
        <p class="form-note form-note--inset">Add <code>"custom/cupo"</code> to <code>~/.config/waybar/config.jsonc</code>. Left-click toggles the Cupo popover; right-click forces a refresh.</p>
      </div>
    </section>
  </div>`;
}

function renderNotificationsTab(state: UIState): string {
  const s = state.settings;
  const levels = Array.from(new Set(s.warningThresholds.filter((n) => n >= 50 && n <= 99))).sort(
    (a, b) => a - b
  );
  const displayed = levels.length > 0 ? levels : [80];

  return `<div class="settings-stack">
    <section class="form-group">
      <div class="form-card">
        <div class="form-row">
          <label class="form-label" for="set-notif-enabled">Allow notifications</label>
          <label class="switch">
            <input type="checkbox" id="set-notif-enabled" data-setting-bool="notificationsEnabled"${s.notificationsEnabled ? ' checked' : ''} />
            <span class="switch-track"></span>
          </label>
        </div>
        ${state.isDemo ? `<div class="form-field-help">Demo mode does not send real OS notifications.</div>` : ''}
      </div>
    </section>

    <section class="form-group">
      <div class="form-group-title">Warn at</div>
      <div class="form-card">
        ${displayed
          .map(
            (lvl, idx) => `<div class="form-row">
              <span class="form-label tabular-nums">${lvl}%</span>
              <div class="threshold-controls">
                <button type="button" class="btn btn-subtle btn-xs" data-threshold-step="-1" data-threshold-idx="${idx}" ${lvl <= 50 ? 'disabled' : ''} aria-label="Decrease threshold">−</button>
                <button type="button" class="btn btn-subtle btn-xs" data-threshold-step="1" data-threshold-idx="${idx}" ${lvl >= 99 ? 'disabled' : ''} aria-label="Increase threshold">+</button>
                <button type="button" class="icon-btn" data-threshold-remove="${idx}" ${displayed.length <= 1 ? 'disabled' : ''} title="Remove threshold" aria-label="Remove threshold">${uiIcon('close', 13)}</button>
              </div>
            </div>`
          )
          .join('')}
        <div class="form-row">
          <button type="button" class="btn btn-subtle btn-xs" data-threshold-add="1"${displayed.length >= 3 ? ' disabled' : ''}>${uiIcon('plus', 12)} Add Level</button>
          <span class="form-field-help">1 to 3 thresholds (50%–99%)</span>
        </div>
      </div>
      <p class="form-note">Cupo sends one notification when a window reaches each level.</p>
    </section>

    <section class="form-group">
      <div class="form-card">
        <div class="form-row">
          <label class="form-label" for="set-notif-reset">Tell me when a window resets</label>
          <label class="switch">
            <input type="checkbox" id="set-notif-reset" data-setting-bool="notifyOnReset"${s.notifyOnReset ? ' checked' : ''} />
            <span class="switch-track"></span>
          </label>
        </div>
        <div class="form-row">
          <label class="form-label" for="set-notif-pace">Warn me when a window is on pace to run out</label>
          <label class="switch">
            <input type="checkbox" id="set-notif-pace" data-setting-bool="notifyOnPace"${s.notifyOnPace ? ' checked' : ''} />
            <span class="switch-track"></span>
          </label>
        </div>
      </div>
      <p class="form-note">A pace warning comes once per window, while there is still time before it resets.</p>
    </section>

    <section class="form-group">
      <div class="form-card">
        <div class="form-row">
          <button type="button" class="btn btn-subtle" data-action="send-test-notification"${!s.notificationsEnabled ? ' disabled' : ''}>
            ${uiIcon('bell', 14)}
            <span>Send Test Notification</span>
          </button>
        </div>
      </div>
    </section>
  </div>`;
}

function renderAIRewirePanel(state: UIState): string {
  const ai = state.aiRewire;
  if (!ai || !ai.available) {
    return `<section class="form-group">
      <div class="form-group-title">AI-Rewire (Hermes Shared Brain)</div>
      <div class="form-card">
        <p class="form-note form-note--inset">Install <code>ai-rewire</code> to manage shared profile, Hermes operating memory, locked skills, and brain rebuilds directly from Cupo.</p>
      </div>
    </section>`;
  }

  const profPct = Math.min(100, Math.round((ai.profileBytes / Math.max(1, ai.profileCapBytes)) * 100));
  const memPct = Math.min(
    100,
    Math.round((ai.operatingMemoryBytes / Math.max(1, ai.operatingMemoryCapBytes)) * 100)
  );
  const profOver = ai.profileBytes > ai.profileCapBytes;
  const memOver = ai.operatingMemoryBytes > ai.operatingMemoryCapBytes;
  const lastRebuilt = parseDate(ai.lastRebuiltAt);

  return `<section class="form-group">
    <div class="form-group-header">
      <span class="form-group-title">AI-Rewire (Hermes Shared Brain)</span>
      <button type="button" class="btn btn-subtle btn-xs" data-action="ai-rewire-rebuild"${ai.running ? ' disabled' : ''}>
        ${ai.running ? `<span class="spinner"></span> Rebuilding…` : `${uiIcon('brain', 13)} Rebuild Brain`}
      </button>
    </div>
    <div class="form-card hermes-card">
      <div class="hermes-stats">
        <span class="plan-badge tabular-nums">${ai.sessionCount.toLocaleString()} sessions</span>
        <span class="plan-badge tabular-nums">${ai.memoryFileCount} memories</span>
        ${lastRebuilt ? `<span class="hermes-rebuilt">Rebuilt ${escapeHtml(formatAge(lastRebuilt, state.now))}</span>` : ''}
      </div>

      <div class="hermes-block">
        <div class="hermes-block-head">
          <label class="form-label" for="ai-rewire-profile">Shared profile</label>
          <span class="hermes-cap tabular-nums${profOver ? ' is-over' : ''}" id="ai-rewire-profile-cap">${ai.profileBytes} / ${ai.profileCapBytes} B</span>
        </div>
        <div class="cap-bar"><div class="cap-bar-fill${profOver ? ' is-over' : ''}" style="width:${profPct}%"></div></div>
        <textarea id="ai-rewire-profile" class="form-textarea" rows="3">${escapeHtml(ai.profile)}</textarea>
        <div class="hermes-block-actions">
          <button type="button" class="btn btn-subtle btn-xs" data-action="ai-rewire-save-profile"${ai.running ? ' disabled' : ''}>Save Profile</button>
        </div>
      </div>

      <div class="hermes-block">
        <div class="hermes-block-head">
          <label class="form-label" for="ai-rewire-memory">Operating memory</label>
          <span class="hermes-cap tabular-nums${memOver ? ' is-over' : ''}" id="ai-rewire-memory-cap">${ai.operatingMemoryBytes} / ${ai.operatingMemoryCapBytes} B</span>
        </div>
        <div class="cap-bar"><div class="cap-bar-fill${memOver ? ' is-over' : ''}" style="width:${memPct}%"></div></div>
        <textarea id="ai-rewire-memory" class="form-textarea" rows="3">${escapeHtml(ai.operatingMemory)}</textarea>
        <div class="hermes-block-actions">
          <button type="button" class="btn btn-subtle btn-xs" data-action="ai-rewire-save-memory"${ai.running ? ' disabled' : ''}>Save Operating Memory</button>
        </div>
      </div>

      <div class="hermes-block">
        <div class="form-label">Skills</div>
        <div class="hermes-skills">
          ${
            ai.skills.length === 0
              ? `<span class="form-field-help">No skills installed yet.</span>`
              : ai.skills
                  .map(
                    (sk) => `<div class="hermes-skill-row">
                      <span class="hermes-skill-name">${escapeHtml(sk.name)}</span>
                      <div class="hermes-skill-actions">
                        <span class="skill-badge${sk.locked ? ' is-locked' : ''}">${sk.locked ? 'Locked' : 'Unlocked'}</span>
                        <button type="button" class="btn btn-subtle btn-xs" data-action="ai-rewire-toggle-lock" data-skill-name="${escapeHtml(sk.name)}" data-skill-locked="${sk.locked ? '1' : '0'}"${ai.running ? ' disabled' : ''}>
                          ${sk.locked ? `${uiIcon('unlock', 12)} Unlock` : `${uiIcon('lock', 12)} Lock`}
                        </button>
                      </div>
                    </div>`
                  )
                  .join('')
          }
        </div>
      </div>

      <p class="form-note form-note--inset">${escapeHtml(ai.statusText)}</p>
    </div>
  </section>`;
}

function renderPrivacyTab(state: UIState): string {
  const s = state.settings;
  return `<div class="settings-stack">
    <section class="form-group">
      <div class="form-card">
        <div class="form-row">
          <label class="form-label" for="set-hide-emails">Hide account email addresses</label>
          <label class="switch">
            <input type="checkbox" id="set-hide-emails" data-setting-bool="hideAccountLabels"${s.hideAccountLabels ? ' checked' : ''} />
            <span class="switch-track"></span>
          </label>
        </div>
      </div>
      <p class="form-note">Hides the account label some agents report, such as the email address of the signed-in account.</p>
    </section>

    <section class="form-group">
      <div class="form-group-title">Backup & Data</div>
      <div class="form-card">
        <div class="action-button-grid">
          <button type="button" class="btn btn-subtle" data-action="export-backup">${uiIcon('download', 14)} Export Backup…</button>
          <button type="button" class="btn btn-subtle" data-action="import-backup">${uiIcon('upload', 14)} Import Backup…</button>
          <button type="button" class="btn btn-subtle" data-action="export-csv">${uiIcon('download', 14)} Export Usage History CSV…</button>
          <button type="button" class="btn btn-subtle" data-action="open-data-folder">${uiIcon('folder', 14)} Open Data Folder</button>
        </div>
        <div class="form-row" style="margin-top:8px;">
          <button type="button" class="btn btn-danger-ghost btn-xs" data-action="clear-history">Clear Usage History…</button>
          ${state.platform.dataDir ? `<span class="form-field-help">${escapeHtml(state.platform.dataDir)}</span>` : ''}
        </div>
      </div>
      <p class="form-note">A backup holds your agents and settings, never a sign-in token. Restoring one replaces your current agents and settings.</p>
    </section>

    ${renderAIRewirePanel(state)}

    <section class="form-group">
      <div class="form-group-title">What each agent reads</div>
      <div class="form-card provider-privacy-scroll">
        ${PROVIDER_CATALOG.map(
          (p) => `<div class="provider-privacy-row">
            <span class="provider-privacy-icon">${renderProviderIcon({ kind: p.kind, size: 24 })}</span>
            <div>
              <div class="provider-privacy-name">${escapeHtml(p.displayName)}</div>
              <div class="provider-privacy-note">${escapeHtml(p.dataSourceNote)}</div>
            </div>
          </div>`
        ).join('')}
      </div>
      <p class="form-note">Cupo runs each agent’s command-line tool with restricted environment & permissions so checking usage never touches your personal files.</p>
    </section>
  </div>`;
}

function renderAboutTab(state: UIState): string {
  return `<div class="about-tab">
    <div class="about-logo">${renderCupoAppIcon(84)}</div>
    <h2 class="about-name">Cupo</h2>
    <div class="about-version">Version ${escapeHtml(state.platform.version)}</div>
    <div class="about-platform-badge">${escapeHtml(state.platform.label)}</div>
    <p class="about-tagline">Keeps your AI agents’ usage windows in view.</p>
    <p class="about-legal">Cupo is open source, released under the MIT License.</p>
    <p class="about-legal">Cupo is an independent tool and is not affiliated with Anthropic, OpenAI, Google or xAI.</p>
    <div class="about-links">
      <button type="button" class="btn btn-subtle btn-xs" data-action="open-url" data-url="https://github.com/danielcosenza/Cupo">Source Code</button>
      <button type="button" class="btn btn-subtle btn-xs" data-action="open-url" data-url="https://github.com/danielcosenza/Cupo/issues">Support</button>
    </div>
  </div>`;
}

export function renderSettingsModalHtml(state: UIState, activeTab: SettingsTabId): string {
  const tabs: Array<{ id: SettingsTabId; label: string; icon: Parameters<typeof uiIcon>[0] }> = [
    { id: 'general', label: 'General', icon: 'settings' },
    { id: 'tray', label: 'Tray / Bar', icon: 'bar' },
    { id: 'notifications', label: 'Notifications', icon: 'bell' },
    { id: 'privacy', label: 'Privacy & Data', icon: 'shield' },
    { id: 'about', label: 'About', icon: 'info' },
  ];

  let tabBody = '';
  switch (activeTab) {
    case 'general':
      tabBody = renderGeneralTab(state);
      break;
    case 'tray':
      tabBody = renderTrayTab(state);
      break;
    case 'notifications':
      tabBody = renderNotificationsTab(state);
      break;
    case 'privacy':
      tabBody = renderPrivacyTab(state);
      break;
    case 'about':
      tabBody = renderAboutTab(state);
      break;
  }

  return `<div class="modal-backdrop" data-modal-backdrop="1">
    <div class="modal modal--settings" role="dialog" aria-modal="true" aria-labelledby="settings-title">
      <div class="modal-header modal-header--row">
        <h2 id="settings-title" class="modal-title">Settings</h2>
        <button type="button" class="icon-btn" data-action="close-modal" aria-label="Close">${uiIcon('close', 16)}</button>
      </div>
      <div class="settings-tabs" role="tablist">
        ${tabs
          .map(
            (t) => `<button
              type="button"
              role="tab"
              aria-selected="${activeTab === t.id ? 'true' : 'false'}"
              class="settings-tab${activeTab === t.id ? ' is-active' : ''}"
              data-settings-tab="${t.id}"
            >
              ${uiIcon(t.icon, 15)}
              <span>${t.label}</span>
            </button>`
          )
          .join('')}
      </div>
      <div class="modal-body settings-body">${tabBody}</div>
    </div>
  </div>`;
}
