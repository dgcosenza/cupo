import { renderUsageBarHtml } from '../charts';
import {
  computeOverviewSummary,
  escapeHtml,
  formatCountdown,
  groupWindows,
  presentWindow,
  projectWindow,
  roundResetInstant,
  severityColor,
  severityForUsedFraction,
} from '../format';
import { renderAccountIcon, uiIcon } from '../icons';
import type { UIState } from '../store';
import type { AgentAccount, QuotaWindow } from '../types';
import { renderAIRewireButtonHtml } from './rewire';

function renderPopoverWindowRow(w: QuotaWindow, state: UIState): string {
  const p = presentWindow(w, state.settings.displayMode, state.settings.clockFormat, state.now);
  // In the compact tray popover (matching menubar.png), the bar pill shows clear severity color
  // while remaining mode displays `% left` with crisp readable contrast.
  const barFraction = p.hasReading
    ? state.settings.displayMode === 'used'
      ? p.usedFraction
      : p.gaugeFraction
    : 0;
  const barColor =
    p.hasReading && !p.isDisabled
      ? severityColor(severityForUsedFraction(p.usedFraction))
      : 'var(--text-secondary)';

  return `<div class="popover-window-row${p.isDisabled ? ' is-disabled' : ''}">
    <div class="popover-win-left">
      <div class="popover-win-title">${escapeHtml(p.title)}</div>
      ${p.absoluteTime ? `<div class="popover-win-time">${escapeHtml(p.absoluteTime)}</div>` : ''}
    </div>
    <div class="popover-win-bar">
      ${renderUsageBarHtml({
        fraction: barFraction,
        height: 6,
        isDisabled: p.isDisabled,
        isUnknown: !p.hasReading,
        gaugeColor: barColor,
        trackColor: p.gaugeTrackColor,
      })}
    </div>
    <div class="popover-win-val tabular-nums">
      <span class="popover-win-num">${escapeHtml(p.value)}</span>
      ${p.caption ? `<span class="popover-win-cap">${escapeHtml(p.caption)}</span>` : ''}
    </div>
    <div class="popover-win-reset tabular-nums">${escapeHtml(p.statusLine)}</div>
  </div>`;
}

function renderPopoverAccountBlock(account: AgentAccount, state: UIState): string {
  const snap = state.snapshots[account.id];
  const projected = (snap?.windows ?? []).map((w) => projectWindow(w, state.now));
  const groups = groupWindows(projected);

  let statusHtml = '';
  if (snap && snap.status.kind !== 'ok') {
    const icon =
      snap.status.kind === 'needsAuthentication'
        ? uiIcon('needsAuth', 14, 'status-icon--warn')
        : snap.status.kind === 'unavailable'
          ? uiIcon('unavailable', 14, 'status-icon--muted')
          : uiIcon('warning', 13, 'status-icon--warn');
    statusHtml = `<div class="popover-status-line">
      <span class="status-banner-icon">${icon}</span>
      <span>${escapeHtml(snap.status.message || 'Cupo could not update this agent.')}</span>
    </div>`;
  }

  let bodyHtml = '';
  if (!snap) {
    bodyHtml = `<div class="popover-muted-line">Loading…</div>`;
  } else if (projected.length === 0) {
    bodyHtml = statusHtml || `<div class="popover-muted-line">No usage windows reported.</div>`;
    statusHtml = '';
  } else {
    const staleClass = snap.status.kind !== 'ok' ? ' is-stale' : '';
    bodyHtml = `<div class="popover-windows${staleClass}">
      ${groups
        .map(
          (g) => `${g.name ? `<div class="popover-group-heading">${escapeHtml(g.name)}</div>` : ''}
            ${g.windows.map((w) => renderPopoverWindowRow(w, state)).join('')}`
        )
        .join('')}
    </div>`;
  }

  return `<button type="button" class="popover-agent-block" data-popover-open-agent="${escapeHtml(account.id)}">
    <div class="popover-agent-header">
      <span class="popover-agent-icon">${renderAccountIcon(account, 22)}</span>
      <span class="popover-agent-name">${escapeHtml(account.name)}</span>
      ${snap?.planName ? `<span class="plan-badge">${escapeHtml(snap.planName)}</span>` : ''}
    </div>
    ${statusHtml}
    ${bodyHtml}
  </button>`;
}

export function renderPopoverHtml(state: UIState): string {
  const enabled = state.accounts.filter((a) => a.isEnabled);
  const summary = computeOverviewSummary(state.accounts, state.snapshots, state.now);

  let nextResetText = 'No window is in use';
  if (summary.nextReset) {
    const target = roundResetInstant(summary.nextReset.date);
    const countdown =
      target.getTime() <= state.now.getTime()
        ? 'Resetting now'
        : `in ${formatCountdown(state.now, target, 'compact')}`;
    nextResetText = `Next reset: ${summary.nextReset.accountName} · ${summary.nextReset.windowTitle} ${countdown}`;
  }

  let listContent = '';
  if (state.accounts.length === 0) {
    listContent = `<div class="popover-empty">
      <p>No agents yet</p>
      <button type="button" class="btn btn-primary btn-xs" data-popover-open-main="1">Add Agent</button>
    </div>`;
  } else if (enabled.length === 0) {
    listContent = `<div class="popover-empty"><p>All agents are paused.</p></div>`;
  } else {
    listContent = enabled.map((acc) => renderPopoverAccountBlock(acc, state)).join('');
  }

  const toastHtml = state.toast
    ? `<div class="popover-toast popover-toast--${state.toast.tone}" role="status">${escapeHtml(state.toast.text)}</div>`
    : '';

  return `<div class="popover-root" role="dialog" aria-label="Cupo Tray Popover">
    <header class="popover-header">
      <span class="popover-title">Cupo</span>
      <div class="popover-header-actions">
        ${renderAIRewireButtonHtml(state, 'popover')}
        <button
          type="button"
          class="icon-btn${state.refreshingAll ? ' is-spinning' : ''}"
          data-action="refresh-all"
          ${enabled.length === 0 ? 'disabled' : ''}
          title="Refresh All"
          aria-label="Refresh All"
        >${uiIcon('refresh', 15)}</button>
        <button
          type="button"
          class="icon-btn"
          data-popover-open-main="1"
          title="Open Cupo"
          aria-label="Open Cupo"
        >${uiIcon('window', 15)}</button>
      </div>
    </header>
    ${toastHtml}
    <div id="popover-scroll" class="popover-scroll">${listContent}</div>
    <footer class="popover-footer">
      <div class="popover-next-reset tabular-nums">${escapeHtml(nextResetText)}</div>
      <div class="popover-footer-actions">
        <button type="button" class="popover-link-btn" data-popover-settings="1">Settings…</button>
        <button type="button" class="popover-link-btn" data-popover-quit="1">Quit Cupo</button>
      </div>
    </footer>
  </div>`;
}
