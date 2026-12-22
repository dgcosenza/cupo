import { getAccountIdentity } from '../catalog';
import { renderUsageBarHtml, renderUsageRingSvg } from '../charts';
import {
  computeForecast,
  computeOverviewSummary,
  escapeHtml,
  forecastOutlookIcon,
  forecastSummary,
  formatAgentSubtitle,
  formatCountdown,
  formatForecastFooter,
  groupWindows,
  mostConstrainedWindow,
  parseDate,
  presentWindow,
  projectWindow,
  roundResetInstant,
} from '../format';
import { renderAccountIcon, uiIcon } from '../icons';
import type { UIState } from '../store';
import type { AgentAccount, QuotaWindow, SnapshotStatus, UsageSnapshot } from '../types';

function renderStatusBanner(status: SnapshotStatus): string {
  if (status.kind === 'ok') return '';
  const icon =
    status.kind === 'needsAuthentication'
      ? uiIcon('needsAuth', 16, 'status-icon--warn')
      : status.kind === 'unavailable'
        ? uiIcon('unavailable', 16, 'status-icon--muted')
        : uiIcon('warning', 15, 'status-icon--warn');
  const msg =
    status.message?.trim() ||
    (status.kind === 'needsAuthentication'
      ? 'Sign-in needed to read usage.'
      : status.kind === 'unavailable'
        ? 'Usage is currently unavailable.'
        : 'Cupo could not update this agent.');
  return `<div class="status-banner status-banner--${status.kind}">
    <span class="status-banner-icon">${icon}</span>
    <span class="status-banner-text">${escapeHtml(msg)}</span>
  </div>`;
}

function renderCardGauge(
  w: QuotaWindow,
  state: UIState,
  ringSize: number,
  lineWidth: number
): string {
  const hostLabel = state.platform.os === 'macos' ? 'this Mac' : 'this machine';
  const p = presentWindow(w, state.settings.displayMode, state.settings.clockFormat, state.now, hostLabel);
  const fontSize = ringSize >= 70 ? 18 : 13.5;

  return `<div class="card-gauge-block">
    <div class="card-gauge-row">
      <div class="ring-container" style="width:${ringSize}px;height:${ringSize}px;">
        ${renderUsageRingSvg({
          fraction: p.gaugeFraction,
          size: ringSize,
          lineWidth,
          isDisabled: p.isDisabled,
          isUnknown: !p.hasReading,
          gaugeColor: p.gaugeColor,
          trackColor: p.gaugeTrackColor,
        })}
        <div class="ring-center${p.isDisabled ? ' is-disabled' : ''}">
          <span class="ring-value" style="font-size:${fontSize}px;${p.headlineColor ? `color:${p.headlineColor}` : ''}">${escapeHtml(p.value)}</span>
          ${p.caption ? `<span class="ring-caption">${escapeHtml(p.caption)}</span>` : ''}
        </div>
      </div>
      <div class="card-gauge-meta${p.isDisabled ? ' is-disabled' : ''}">
        <div class="card-gauge-title">${escapeHtml(p.title)}</div>
        <div class="card-gauge-status tabular-nums">${escapeHtml(p.statusLine)}</div>
        ${p.resetLine ? `<div class="card-gauge-status tabular-nums">${escapeHtml(p.resetLine)}</div>` : ''}
        ${p.absoluteTime ? `<div class="card-gauge-time">${escapeHtml(p.absoluteTime)}</div>` : ''}
      </div>
    </div>
    ${p.tokenLine ? `<div class="card-token-line">${escapeHtml(p.tokenLine)}</div>` : ''}
  </div>`;
}

function renderCompactWindowRow(w: QuotaWindow, state: UIState): string {
  const hostLabel = state.platform.os === 'macos' ? 'this Mac' : 'this machine';
  const p = presentWindow(w, state.settings.displayMode, state.settings.clockFormat, state.now, hostLabel);
  const valStyle = p.headlineColor ? `style="color:${p.headlineColor}"` : '';
  return `<div class="compact-window-row${p.isDisabled ? ' is-disabled' : ''}">
    <div class="compact-window-main">
      <div class="compact-window-title-col">
        <div class="compact-window-title">${escapeHtml(p.title)}</div>
        ${p.absoluteTime ? `<div class="compact-window-abs">${escapeHtml(p.absoluteTime)}</div>` : ''}
      </div>
      <div class="compact-window-bar-col">
        ${renderUsageBarHtml({
          fraction: p.gaugeFraction,
          height: 6,
          isDisabled: p.isDisabled,
          isUnknown: !p.hasReading,
          gaugeColor: p.gaugeColor,
          trackColor: p.gaugeTrackColor,
        })}
      </div>
      <div class="compact-window-val-col tabular-nums">
        <span class="compact-window-val" ${valStyle}>${escapeHtml(p.value)}</span>
        ${p.caption ? `<span class="compact-window-cap">${escapeHtml(p.caption)}</span>` : ''}
      </div>
      <div class="compact-window-reset-col tabular-nums">${escapeHtml(p.statusLine)}</div>
    </div>
    ${p.tokenLine ? `<div class="card-token-line">${escapeHtml(p.tokenLine)}</div>` : ''}
  </div>`;
}

function renderAgentCardWindows(
  account: AgentAccount,
  snapshot: UsageSnapshot | undefined,
  state: UIState
): { html: string; isTall: boolean } {
  if (!account.isEnabled && (!snapshot || snapshot.windows.length === 0)) {
    return {
      html: `<div class="card-empty-note">Paused. Turn tracking back on to read this agent.</div>`,
      isTall: false,
    };
  }
  if (!snapshot) {
    return {
      html: `<div class="card-loading"><span class="spinner"></span><span>Loading…</span></div>`,
      isTall: false,
    };
  }
  const projected = snapshot.windows.map((w) => projectWindow(w, state.now));
  if (projected.length === 0) {
    if (snapshot.status.kind !== 'ok') return { html: '', isTall: false };
    return {
      html: `<div class="card-empty-note">No usage windows reported.</div>`,
      isTall: false,
    };
  }

  const groups = groupWindows(projected);
  const hasNamedGroups = groups.some((g) => g.name != null);
  const staleClass = snapshot.status.kind !== 'ok' ? ' is-stale' : '';

  if (hasNamedGroups) {
    const html = `<div class="card-groups${staleClass}">
      ${groups
        .map((g) => {
          const inner =
            g.windows.length === 1
              ? `<div class="card-gauges-single">${renderCardGauge(g.windows[0], state, 68, 7)}</div>`
              : `<div class="card-gauges-pair">${g.windows
                  .map((w) => renderCardGauge(w, state, 56, 6))
                  .join('')}</div>`;
          return `<div class="card-group">
            ${g.name ? `<div class="card-group-heading">${escapeHtml(g.name)}</div>` : ''}
            ${inner}
          </div>`;
        })
        .join('')}
    </div>`;
    return { html, isTall: groups.length >= 2 && projected.length >= 4 };
  }

  if (projected.length === 1) {
    return {
      html: `<div class="card-gauges-single${staleClass}">${renderCardGauge(projected[0], state, 72, 7.5)}</div>`,
      isTall: false,
    };
  }
  if (projected.length === 2) {
    return {
      html: `<div class="card-gauges-pair${staleClass}">${projected
        .map((w) => renderCardGauge(w, state, 56, 6))
        .join('')}</div>`,
      isTall: false,
    };
  }
  return {
    html: `<div class="card-compact-list${staleClass}">${projected
      .map((w) => renderCompactWindowRow(w, state))
      .join('')}</div>`,
    isTall: false,
  };
}

function renderCardFooter(
  account: AgentAccount,
  snapshot: UsageSnapshot | undefined,
  state: UIState
): string {
  if (!account.isEnabled || !snapshot || snapshot.status.kind !== 'ok') return '';
  const identity = getAccountIdentity(account);
  const projected = snapshot.windows.map((w) => projectWindow(w, state.now));

  const isManualFooter =
    identity.isManuallyTracked ||
    snapshot.source === 'manual' ||
    (account.provider === 'geminiApp' &&
      account.manualWindows.length > 0 &&
      snapshot.source === 'demo');

  if (isManualFooter) {
    const hasMissing = projected.some((w) => w.reading === 'missing');
    const hasOutdated = projected.some((w) => w.reading === 'outdated');
    const prompt = hasMissing
      ? 'Enter your current usage to start tracking.'
      : hasOutdated
        ? 'A window has reset. Enter your current usage to keep tracking.'
        : null;
    const constrained = mostConstrainedWindow(projected);
    let forecastHtml = '';
    if (constrained && !prompt) {
      const readingDate = parseDate(snapshot.dataAsOf ?? snapshot.lastSuccessAt);
      const fc = computeForecast(
        constrained,
        state.historyCache[account.id] ?? [],
        state.now,
        readingDate
      );
      const sentence = formatForecastFooter(
        constrained,
        projected.length,
        forecastSummary(fc, state.now),
        true
      );
      forecastHtml = `<div class="card-forecast">
        <span class="card-forecast-icon">${uiIcon(forecastOutlookIcon(fc.outlook) as Parameters<typeof uiIcon>[0], 13)}</span>
        <span>${escapeHtml(sentence)}</span>
      </div>`;
    }
    return `<div class="card-divider"></div>
      <div class="card-manual-footer">
        ${prompt ? `<div class="card-manual-prompt">${escapeHtml(prompt)}</div>` : forecastHtml}
        <button type="button" class="btn btn-subtle btn-xs" data-action="update-usage" data-account-id="${escapeHtml(account.id)}">Update Usage…</button>
      </div>`;
  }

  const constrained = mostConstrainedWindow(projected);
  if (!constrained) return '';
  const readingDate = parseDate(snapshot.dataAsOf ?? snapshot.lastSuccessAt);
  const fc = computeForecast(
    constrained,
    state.historyCache[account.id] ?? [],
    state.now,
    readingDate
  );
  const sentence = formatForecastFooter(
    constrained,
    projected.length,
    forecastSummary(fc, state.now),
    true
  );

  return `<div class="card-divider"></div>
    <div class="card-forecast">
      <span class="card-forecast-icon">${uiIcon(forecastOutlookIcon(fc.outlook) as Parameters<typeof uiIcon>[0], 13)}</span>
      <span>${escapeHtml(sentence)}</span>
    </div>`;
}

export function renderOverviewHtml(state: UIState): string {
  const showWarning =
    Boolean(state.storageWarning) && state.storageWarning !== state.dismissedStorageWarning;
  const summary = computeOverviewSummary(state.accounts, state.snapshots, state.now);

  const nextResetCountdown = summary.nextReset
    ? formatCountdown(state.now, roundResetInstant(summary.nextReset.date), 'compact')
    : '—';
  const nextResetSub = summary.nextReset
    ? `${summary.nextReset.accountName} · ${summary.nextReset.windowTitle}`
    : 'No window in use';

  const warningHtml = showWarning
    ? `<div class="storage-warning-banner" role="alert">
        <span class="status-banner-icon">${uiIcon('warning', 16, 'status-icon--warn')}</span>
        <span class="storage-warning-text">${escapeHtml(state.storageWarning!)}</span>
        <button type="button" class="btn btn-subtle btn-xs" data-action="dismiss-storage-warning">Dismiss</button>
      </div>`
    : '';

  if (state.accounts.length === 0) {
    return `<div class="overview-page">
      ${warningHtml}
      <div class="empty-state">
        <div class="empty-state-icon">${uiIcon('radar', 44)}</div>
        <h2>No Agents Yet</h2>
        <p>Add an agent to see how much of each usage window you have left.</p>
        <button type="button" class="btn btn-primary" data-action="open-add">Add Agent…</button>
      </div>
    </div>`;
  }

  const summaryHtml = `<section class="kpi-grid" aria-label="Overview summary">
    <div class="kpi-card">
      <div class="kpi-label">Tracking</div>
      <div class="kpi-value tabular-nums">${summary.trackedCount} ${summary.trackedCount === 1 ? 'agent' : 'agents'}</div>
    </div>
    ${
      summary.attentionCount > 0
        ? `<button type="button" class="kpi-card kpi-card--interactive" data-action="open-attention" title="View agents needing attention">
            <div class="kpi-label">Need attention</div>
            <div class="kpi-value kpi-value--attention tabular-nums">
              <span class="attention-dot" aria-hidden="true"></span>
              <span>${summary.attentionCount}</span>
            </div>
          </button>`
        : `<div class="kpi-card">
            <div class="kpi-label">Need attention</div>
            <div class="kpi-value tabular-nums">0</div>
          </div>`
    }
    <div class="kpi-card">
      <div class="kpi-label">Next reset</div>
      <div class="kpi-value tabular-nums">${escapeHtml(nextResetCountdown)}</div>
      <div class="kpi-subtitle">${escapeHtml(nextResetSub)}</div>
    </div>
  </section>`;

  const cardsHtml = state.accounts
    .map((acc) => {
      const snap = state.snapshots[acc.id];
      const subtitle = formatAgentSubtitle(acc, snap, state.now);
      const isRefreshing = state.refreshingAll || state.refreshingIds.has(acc.id);
      const { html: windowsHtml, isTall } = renderAgentCardWindows(acc, snap, state);
      const statusHtml = snap ? renderStatusBanner(snap.status) : '';
      const footerHtml = renderCardFooter(acc, snap, state);

      return `<article
        class="agent-card${acc.isEnabled ? '' : ' is-paused'}${isTall ? ' agent-card--tall' : ''}"
        data-card-agent="${escapeHtml(acc.id)}"
        data-account-id="${escapeHtml(acc.id)}"
        tabindex="0"
        role="button"
        aria-label="${escapeHtml(acc.name)}"
      >
        <div class="agent-card-header">
          <div class="agent-card-identity">
            <span class="agent-card-icon">${renderAccountIcon(acc, 32)}</span>
            <div class="agent-card-titles">
              <div class="agent-card-name">${escapeHtml(acc.name)}</div>
              <div class="agent-card-subtitle">${escapeHtml(subtitle)}</div>
            </div>
          </div>
          <div class="agent-card-actions">
            ${snap?.planName ? `<span class="plan-badge">${escapeHtml(snap.planName)}</span>` : ''}
            <button
              type="button"
              class="icon-btn card-refresh-btn${isRefreshing ? ' is-spinning' : ''}"
              data-action="refresh-account"
              data-account-id="${escapeHtml(acc.id)}"
              ${acc.isEnabled ? '' : 'disabled'}
              title="Refresh ${escapeHtml(acc.name)}"
              aria-label="Refresh ${escapeHtml(acc.name)}"
            >${uiIcon('refresh', 13)}</button>
          </div>
        </div>
        ${statusHtml}
        <div class="agent-card-body">${windowsHtml}</div>
        ${footerHtml}
      </article>`;
    })
    .join('');

  return `<div class="overview-page">
    ${warningHtml}
    ${summaryHtml}
    <section class="agent-grid" aria-label="Tracked agents">${cardsHtml}</section>
  </div>`;
}
