import { getAccountIdentity } from '../catalog';
import { escapeHtml, manualWindowHasEntered } from '../format';
import { renderAccountIcon, uiIcon } from '../icons';
import type { UIState } from '../store';
import type { ManualWindowUpdate } from '../types';

function toLocalInput(iso: string): string {
  const d = new Date(iso);
  if (!Number.isFinite(d.getTime())) return '';
  const pad = (n: number) => (n < 10 ? `0${n}` : String(n));
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

const NEVER_ENTERED = '0001-01-01T00:00:00Z';

function resolveEditableManualWindows(state: UIState, accountId: string) {
  const account = state.accounts.find((a) => a.id === accountId);
  if (!account) return [];
  if (account.manualWindows.length > 0) return account.manualWindows;
  const snap = state.snapshots[accountId];
  if (account.provider === 'museCode' && snap?.source === 'manual') {
    const nowMs = state.now.getTime();
    return [
      {
        id: '00000000-0000-4000-8000-00000000A501',
        title: '5-hour window',
        kind: 'fiveHour' as const,
        periodSeconds: 5 * 3600,
        anchor: new Date(nowMs + 5 * 3600 * 1000).toISOString(),
        usedPercent: 0,
        usedUpdatedAt: NEVER_ENTERED,
        followsCalendarMonth: false,
        scheduleIsPlaceholder: true,
      },
      {
        id: '00000000-0000-4000-8000-00000000A502',
        title: 'Weekly',
        kind: 'weekly' as const,
        periodSeconds: 7 * 86_400,
        anchor: new Date(nowMs + 7 * 86_400 * 1000).toISOString(),
        usedPercent: 0,
        usedUpdatedAt: NEVER_ENTERED,
        followsCalendarMonth: false,
        scheduleIsPlaceholder: true,
      },
    ];
  }
  return [];
}

export function renderUpdateUsageModalHtml(state: UIState, accountId: string): string {
  const account = state.accounts.find((a) => a.id === accountId);
  if (!account) return '';
  const identity = getAccountIdentity(account);
  const editableWindows = resolveEditableManualWindows(state, accountId);

  const windowsHtml = editableWindows
    .map((mw) => {
      const entered = manualWindowHasEntered(mw);
      const val = Math.round(mw.usedPercent);
      return `<section class="form-group" data-uu-window="${escapeHtml(mw.id)}">
        <div class="form-group-title">${escapeHtml(mw.title || 'Window')}</div>
        <div class="form-card">
          <div class="form-row">
            <label class="form-label">Used</label>
            <div class="slider-wrap">
              <input
                type="range"
                min="0"
                max="100"
                step="1"
                class="form-slider"
                data-uu-slider="${escapeHtml(mw.id)}"
                data-uu-touched="${entered ? '1' : '0'}"
                value="${val}"
              />
              <span class="slider-val tabular-nums" data-uu-display="${escapeHtml(mw.id)}">${entered ? `${val}%` : '—'}</span>
            </div>
          </div>
          <div class="form-row">
            <label class="form-label">${mw.scheduleIsPlaceholder ? 'Resets — check date' : 'Resets'}</label>
            <input
              type="datetime-local"
              class="form-input"
              data-uu-anchor="${escapeHtml(mw.id)}"
              data-uu-placeholder="${mw.scheduleIsPlaceholder ? '1' : '0'}"
              value="${escapeHtml(toLocalInput(mw.anchor))}"
            />
          </div>
        </div>
      </section>`;
    })
    .join('');

  return `<div class="modal-backdrop" data-modal-backdrop="1">
    <div class="modal modal--sm" role="dialog" aria-modal="true" aria-labelledby="uu-title">
      <div class="modal-header modal-header--row">
        <div class="uu-header-id">
          ${renderAccountIcon(account, 32)}
          <div>
            <h2 id="uu-title" class="modal-title">Update Usage</h2>
            <p class="modal-subtitle">${escapeHtml(account.name)}</p>
          </div>
        </div>
        ${
          identity.usagePageUrl
            ? `<button type="button" class="btn btn-subtle btn-xs" data-action="open-url" data-url="${escapeHtml(identity.usagePageUrl)}">${uiIcon('external', 12)} Usage Limits</button>`
            : `<button type="button" class="icon-btn" data-action="close-modal" aria-label="Close">${uiIcon('close', 16)}</button>`
        }
      </div>
      <div class="modal-body" id="update-usage-form" data-account-id="${escapeHtml(account.id)}">
        ${windowsHtml || `<p class="modal-subtitle">No manual windows configured for this agent.</p>`}
      </div>
      <div class="modal-footer modal-footer--end">
        <button type="button" class="btn btn-subtle" data-action="close-modal">Cancel</button>
        <button type="button" class="btn btn-primary" data-action="save-update-usage" data-account-id="${escapeHtml(account.id)}">Save</button>
      </div>
    </div>
  </div>`;
}

export function collectUpdateUsagePayload(container: HTMLElement): ManualWindowUpdate[] {
  const updates: ManualWindowUpdate[] = [];
  const sections = container.querySelectorAll<HTMLElement>('[data-uu-window]');
  sections.forEach((sec) => {
    const id = sec.getAttribute('data-uu-window')!;
    const slider = sec.querySelector<HTMLInputElement>(`[data-uu-slider="${id}"]`);
    const anchorInput = sec.querySelector<HTMLInputElement>(`[data-uu-anchor="${id}"]`);
    const touched = slider?.getAttribute('data-uu-touched') === '1';
    const rawDate = anchorInput?.value ? new Date(anchorInput.value) : null;
    const anchor =
      rawDate && Number.isFinite(rawDate.getTime())
        ? rawDate.toISOString()
        : new Date(Date.now() + 5 * 3600 * 1000).toISOString();
    const isPlaceholder = anchorInput?.getAttribute('data-uu-placeholder') === '1';
    updates.push({
      id,
      usedPercent: touched && slider ? Number(slider.value) : null,
      anchor,
      scheduleIsPlaceholder: isPlaceholder,
    });
  });
  return updates;
}
