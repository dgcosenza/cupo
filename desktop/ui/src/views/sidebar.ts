import { renderUsageRingSvg } from '../charts';
import {
  clampUnit,
  escapeHtml,
  filterAccounts,
  mostConstrainedWindow,
  projectWindow,
  severityColor,
  severityForUsedFraction,
} from '../format';
import { renderAccountIcon, uiIcon } from '../icons';
import type { UIState } from '../store';
import type { AgentAccount, UsageDisplayMode, UsageSnapshot } from '../types';

function renderSidebarIndicator(
  account: AgentAccount,
  snapshot: UsageSnapshot | undefined,
  now: Date,
  mode: UsageDisplayMode
): string {
  if (!account.isEnabled) {
    return `<span class="sidebar-chip sidebar-chip--muted" title="Paused" aria-label="Paused">${uiIcon('pause', 15)}</span>`;
  }
  if (snapshot && snapshot.status.kind !== 'ok') {
    if (snapshot.status.kind === 'needsAuthentication') {
      return `<span class="sidebar-chip sidebar-chip--warn" title="Needs sign-in" aria-label="Needs sign-in">${uiIcon('needsAuth', 15)}</span>`;
    }
    if (snapshot.status.kind === 'unavailable') {
      return `<span class="sidebar-chip sidebar-chip--muted" title="Unavailable" aria-label="Unavailable">${uiIcon('unavailable', 15)}</span>`;
    }
    return `<span class="sidebar-chip sidebar-chip--warn" title="${escapeHtml(snapshot.status.message || 'Could not update')}" aria-label="Could not update">${uiIcon('warning', 14)}</span>`;
  }
  const windows = (snapshot?.windows ?? []).map((w) => projectWindow(w, now));
  const best = mostConstrainedWindow(windows);
  if (!best) return '';
  const used = clampUnit(best.usedFraction);
  const gaugeFraction = mode === 'remaining' ? 1 - used : used;
  const sev = severityForUsedFraction(used);
  const label =
    mode === 'remaining'
      ? `${Math.round((1 - used) * 100)}% left`
      : `${Math.round(used * 100)}% used`;
  const exhaustedRemaining = mode === 'remaining' && sev === 'exhausted';
  return `<span class="sidebar-chip" aria-label="${label}">${renderUsageRingSvg({
    fraction: gaugeFraction,
    usedFraction: used,
    size: 16,
    lineWidth: 3,
    gaugeColor: severityColor(sev),
    trackColor: exhaustedRemaining ? severityColor('exhausted') : null,
    useSeverityColor: true,
  })}</span>`;
}

export function renderSidebarShellHtml(searchQuery: string): string {
  return `<aside class="sidebar" aria-label="Navigation">
    <div class="sidebar-search-wrap">
      <span class="sidebar-search-icon">${uiIcon('search', 14)}</span>
      <input
        type="text"
        id="sidebar-search-input"
        class="sidebar-search-input"
        placeholder="Search agents"
        value="${escapeHtml(searchQuery)}"
        autocomplete="off"
        spellcheck="false"
        aria-label="Search agents"
      />
      <button
        type="button"
        id="sidebar-search-clear"
        class="sidebar-search-clear${searchQuery ? '' : ' hidden'}"
        title="Clear search"
        aria-label="Clear search"
      >${uiIcon('close', 12)}</button>
    </div>
    <nav id="sidebar-list" class="sidebar-list"></nav>
    <div class="sidebar-footer">
      <button type="button" class="sidebar-add-btn" data-action="open-add" title="Add Agent (Ctrl+N)">
        ${uiIcon('plus', 15)}
        <span>Add Agent…</span>
      </button>
      <button type="button" class="icon-btn sidebar-settings-btn" data-action="open-settings" title="Settings (Ctrl+,)" aria-label="Settings">
        ${uiIcon('settings', 16)}
      </button>
    </div>
  </aside>`;
}

export function renderSidebarListHtml(state: UIState): string {
  const isFiltering = state.searchQuery.trim().length > 0;
  const visible = filterAccounts(state.accounts, state.searchQuery);
  const overviewSelected = state.selection.kind === 'overview';

  const agentRows =
    visible.length > 0
      ? visible
          .map((acc) => {
            const selected =
              state.selection.kind === 'agent' && state.selection.id === acc.id;
            const snap = state.snapshots[acc.id];
            const indicator = renderSidebarIndicator(
              acc,
              snap,
              state.now,
              state.settings.displayMode
            );
            return `<button
              type="button"
              class="sidebar-row sidebar-agent-row${selected ? ' is-selected' : ''}${acc.isEnabled ? '' : ' is-paused'}"
              data-select-agent="${escapeHtml(acc.id)}"
              data-account-id="${escapeHtml(acc.id)}"
              draggable="${!isFiltering}"
              aria-current="${selected ? 'page' : 'false'}"
            >
              <span class="sidebar-agent-icon">${renderAccountIcon(acc, 20)}</span>
              <span class="sidebar-agent-name">${escapeHtml(acc.name)}</span>
              ${indicator}
            </button>`;
          })
          .join('')
      : isFiltering
        ? `<div class="sidebar-empty">No agents match “${escapeHtml(state.searchQuery.trim())}”.</div>`
        : `<div class="sidebar-empty">No agents yet.</div>`;

  return `<button
      type="button"
      class="sidebar-row sidebar-overview-row${overviewSelected ? ' is-selected' : ''}"
      data-select-overview="1"
      aria-current="${overviewSelected ? 'page' : 'false'}"
    >
      <span class="sidebar-overview-icon">${uiIcon('grid', 15)}</span>
      <span class="sidebar-agent-name">Overview</span>
    </button>
    <div class="sidebar-section-label">Agents</div>
    <div class="sidebar-agents" role="list">${agentRows}</div>`;
}
