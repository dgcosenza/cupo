import { getAccountIdentity } from '../catalog';
import { renderElapsedBarHtml, renderHistoryChartHtml, renderUsageRingSvg } from '../charts';
import {
  clampUnit,
  computeForecast,
  escapeHtml,
  forecastOutlookIcon,
  forecastSummary,
  formatAgentSubtitle,
  formatPercent,
  formatTokens,
  groupWindows,
  parseDate,
  presentWindow,
  projectWindow,
} from '../format';
import { renderAccountIcon, uiIcon } from '../icons';
import type { UIState } from '../store';
import type { AgentAccount, QuotaWindow, UsageSnapshot } from '../types';

function renderTokenBreakdownTable(w: QuotaWindow, hostLabel: string): string {
  const tb = w.tokenBreakdown;
  if (!tb || w.isDisabled || w.reading !== 'current') return '';
  const rows: Array<[string, number]> = [
    ['Input', tb.input],
    ['Output', tb.output],
    ['Written to cache', tb.cacheWrite],
    ['Re-read from cache', tb.cacheRead],
  ];
  return `<div class="token-breakdown">
    <div class="token-breakdown-heading">Tokens on ${escapeHtml(hostLabel)}</div>
    <div class="token-breakdown-rows">
      ${rows
        .map(
          ([label, val]) => `<div class="token-breakdown-row">
            <span class="token-breakdown-label">${escapeHtml(label)}</span>
            <span class="token-breakdown-value tabular-nums">${escapeHtml(formatTokens(val))}</span>
          </div>`
        )
        .join('')}
    </div>
  </div>`;
}

function renderDetailWindowPanel(
  account: AgentAccount,
  snapshot: UsageSnapshot,
  w: QuotaWindow,
  state: UIState,
  tintHex: string
): string {
  const hostLabel = state.platform.os === 'macos' ? 'this Mac' : 'this machine';
  const p = presentWindow(w, state.settings.displayMode, state.settings.clockFormat, state.now, hostLabel);
  const readingDate = parseDate(snapshot.dataAsOf ?? snapshot.lastSuccessAt);
  const history = state.historyCache[account.id] ?? [];
  const fc = computeForecast(p.projected, history, state.now, readingDate);
  const usedLeftLine =
    p.hasReading && !p.isDisabled
      ? `${formatPercent(p.usedFraction)} used · ${formatPercent(1 - p.usedFraction)} left`
      : null;

  const showForecast =
    !p.isDisabled && p.hasReading && snapshot.status.kind === 'ok';
  const showChart =
    !p.isDisabled && p.hasReading && Boolean(p.projected.resetsAt);

  return `<section class="detail-window-card">
    <div class="detail-window-top">
      <div class="ring-container detail-ring" style="width:108px;height:108px;">
        ${renderUsageRingSvg({
          fraction: p.gaugeFraction,
          size: 108,
          lineWidth: 11,
          isDisabled: p.isDisabled,
          isUnknown: !p.hasReading,
          gaugeColor: p.gaugeColor,
          trackColor: p.gaugeTrackColor,
        })}
        <div class="ring-center${p.isDisabled ? ' is-disabled' : ''}">
          <span class="ring-value detail-ring-value" style="${p.headlineColor ? `color:${p.headlineColor}` : ''}">${escapeHtml(p.value)}</span>
          ${p.caption ? `<span class="ring-caption detail-ring-caption">${escapeHtml(p.caption)}</span>` : ''}
        </div>
      </div>
      <div class="detail-window-meta${p.isDisabled ? ' is-disabled' : ''}">
        <h3 class="detail-window-title">${escapeHtml(p.title)}</h3>
        ${usedLeftLine ? `<div class="detail-window-shares tabular-nums">${escapeHtml(usedLeftLine)}</div>` : ''}
        <div class="detail-window-status tabular-nums">${escapeHtml(p.statusLine)}</div>
        ${p.resetLine ? `<div class="detail-window-status tabular-nums">${escapeHtml(p.resetLine)}</div>` : ''}
        ${p.absoluteTime ? `<div class="detail-window-abs">${escapeHtml(p.absoluteTime)}</div>` : ''}
        ${p.tokenLine ? `<div class="detail-window-tokens">${escapeHtml(p.tokenLine)}</div>` : ''}
      </div>
    </div>
    ${fc.elapsedFraction != null ? renderElapsedBarHtml(clampUnit(fc.elapsedFraction)) : ''}
    ${
      showForecast
        ? `<div class="detail-forecast">
            <span class="card-forecast-icon">${uiIcon(forecastOutlookIcon(fc.outlook) as Parameters<typeof uiIcon>[0], 14)}</span>
            <span>${escapeHtml(forecastSummary(fc, state.now))}</span>
          </div>`
        : ''
    }
    ${renderTokenBreakdownTable(p.projected, hostLabel)}
    ${
      showChart
        ? renderHistoryChartHtml({
            window: p.projected,
            history,
            now: state.now,
            readingAt: readingDate,
            tintHex,
            clockFormat: state.settings.clockFormat,
          })
        : ''
    }
  </section>`;
}

export function renderDetailHtml(state: UIState, accountId: string): string {
  const account = state.accounts.find((a) => a.id === accountId);
  if (!account) {
    return `<div class="detail-page">
      <div class="empty-state">
        <div class="empty-state-icon">${uiIcon('info', 40)}</div>
        <h2>Agent Not Found</h2>
        <p>This agent was deleted or is no longer available.</p>
        <button type="button" class="btn btn-subtle" data-select-overview="1">Back to Overview</button>
      </div>
    </div>`;
  }

  const identity = getAccountIdentity(account);
  const snapshot = state.snapshots[account.id];
  const subtitle = formatAgentSubtitle(account, snapshot, state.now);
  const isRefreshing = state.refreshingAll || state.refreshingIds.has(account.id);

  const showAccountEmail =
    !state.settings.hideAccountLabels && Boolean(snapshot?.accountLabel?.trim());

  const statusHtml =
    snapshot && snapshot.status.kind !== 'ok'
      ? `<div class="detail-status-wrap">
          <div class="status-banner status-banner--${snapshot.status.kind}">
            <span class="status-banner-icon">${
              snapshot.status.kind === 'needsAuthentication'
                ? uiIcon('needsAuth', 16, 'status-icon--warn')
                : snapshot.status.kind === 'unavailable'
                  ? uiIcon('unavailable', 16, 'status-icon--muted')
                  : uiIcon('warning', 15, 'status-icon--warn')
            }</span>
            <span class="status-banner-text">${escapeHtml(snapshot.status.message || 'Could not update this agent.')}</span>
          </div>
          ${
            snapshot.status.kind === 'needsAuthentication' && identity.signInHint
              ? `<div class="detail-signin-hint">${escapeHtml(identity.signInHint)}</div>`
              : ''
          }
        </div>`
      : '';

  let windowsHtml = '';
  if (!account.isEnabled && (!snapshot || snapshot.windows.length === 0)) {
    windowsHtml = `<div class="detail-empty-card">Paused. Turn tracking back on to read this agent.</div>`;
  } else if (!snapshot) {
    windowsHtml = `<div class="detail-empty-card"><span class="spinner"></span> Loading…</div>`;
  } else if (snapshot.windows.length === 0) {
    if (snapshot.status.kind === 'ok') {
      windowsHtml = `<div class="detail-empty-card">No usage windows reported.</div>`;
    }
  } else {
    const projected = snapshot.windows.map((w) => projectWindow(w, state.now));
    const groups = groupWindows(projected);
    const staleClass = snapshot.status.kind !== 'ok' ? ' is-stale' : '';
    windowsHtml = groups
      .map((g) => {
        const single = g.windows.length === 1;
        return `<div class="detail-group${staleClass}">
          ${g.name ? `<h2 class="detail-group-heading">${escapeHtml(g.name)}</h2>` : ''}
          <div class="detail-windows-grid${single ? ' is-single' : ''}">
            ${g.windows
              .map((w) => renderDetailWindowPanel(account, snapshot, w, state, identity.tintHex))
              .join('')}
          </div>
        </div>`;
      })
      .join('');
  }

  const factsHtml =
    snapshot && snapshot.facts.length > 0
      ? `<section class="detail-facts-card">
          <h3 class="detail-section-title">Provider facts</h3>
          <div class="fact-rows">
            ${snapshot.facts
              .map(
                (f) => `<div class="fact-row">
                  <span class="fact-label">${escapeHtml(f.label)}</span>
                  <span class="fact-value tabular-nums">${escapeHtml(f.value)}</span>
                </div>`
              )
              .join('')}
          </div>
        </section>`
      : '';

  const notesHtml = `<section class="detail-notes-card">
    <div class="detail-notes-header">
      <h3 class="detail-section-title">Personal notes</h3>
      <button type="button" class="btn btn-subtle btn-xs hidden" id="detail-save-notes-btn" data-action="save-detail-notes" data-account-id="${escapeHtml(account.id)}">Save notes</button>
    </div>
    <textarea
      id="detail-notes-textarea"
      class="detail-notes-input"
      rows="3"
      placeholder="Add notes about this account, plan renewal, or team limits…"
      data-account-id="${escapeHtml(account.id)}"
      data-original-notes="${escapeHtml(account.notes)}"
    >${escapeHtml(account.notes)}</textarea>
  </section>`;

  return `<div class="detail-page">
    <div class="detail-inner">
      <header class="detail-header">
        <div class="detail-header-left">
          <span class="detail-icon">${renderAccountIcon(account, 56)}</span>
          <div class="detail-header-meta">
            <div class="detail-title-row">
              <h1 class="detail-title">${escapeHtml(account.name)}</h1>
              ${snapshot?.planName ? `<span class="plan-badge plan-badge--lg">${escapeHtml(snapshot.planName)}</span>` : ''}
            </div>
            <div class="detail-subtitle-row">
              <span>${escapeHtml(subtitle)}</span>
              <button
                type="button"
                class="icon-btn detail-inline-refresh${isRefreshing ? ' is-spinning' : ''}"
                data-action="refresh-account"
                data-account-id="${escapeHtml(account.id)}"
                ${account.isEnabled ? '' : 'disabled'}
                title="Refresh"
                aria-label="Refresh"
              >${uiIcon('refresh', 13)}</button>
            </div>
            ${showAccountEmail ? `<div class="detail-account-label">${escapeHtml(snapshot!.accountLabel!)}</div>` : ''}
          </div>
        </div>
        <div class="detail-header-buttons">
          ${
            identity.isManuallyTracked ||
            snapshot?.source === 'manual' ||
            (account.provider === 'geminiApp' &&
              account.manualWindows.length > 0 &&
              snapshot?.source === 'demo')
              ? `<button type="button" class="btn btn-subtle" data-action="update-usage" data-account-id="${escapeHtml(account.id)}">Update Usage…</button>`
              : ''
          }
          ${
            identity.usagePageUrl
              ? `<button type="button" class="btn btn-subtle" data-action="open-url" data-url="${escapeHtml(identity.usagePageUrl)}">
                  ${uiIcon('external', 14)}
                  <span>Open Usage Page</span>
                </button>`
              : ''
          }
        </div>
      </header>
      ${statusHtml}
      ${windowsHtml}
      ${factsHtml}
      <section class="detail-about-data">
        <p>${escapeHtml(identity.windowsNote)}</p>
        <p>${escapeHtml(identity.dataSourceNote)}</p>
      </section>
      ${notesHtml}
    </div>
  </div>`;
}
