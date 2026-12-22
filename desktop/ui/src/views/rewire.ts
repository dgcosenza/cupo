import { escapeHtml, formatAge, parseDate } from '../format';
import { uiIcon } from '../icons';
import type { UIState } from '../store';
import type { AIRewireStatus } from '../types';

export function formatAIRewireTooltip(ai: AIRewireStatus | null, now: Date): string {
  if (!ai) {
    return 'Run AI-Rewire — Sync shared AI memory (Ctrl+Shift+B)';
  }
  if (!ai.available) {
    return 'AI-Rewire — Not installed (install ai-rewire to sync shared AI memory)';
  }
  if (ai.running) {
    return 'AI-Rewire — Rebuilding shared AI brain…';
  }
  const parts: string[] = [];
  if (ai.sessionCount > 0) {
    parts.push(`${ai.sessionCount.toLocaleString()} sessions`);
  }
  if (ai.memoryFileCount > 0) {
    parts.push(`${ai.memoryFileCount} memories`);
  }
  const rebuilt = parseDate(ai.lastRebuiltAt);
  if (rebuilt) {
    parts.push(`rebuilt ${formatAge(rebuilt, now)}`);
  }
  const detail = parts.length > 0 ? ` — ${parts.join(' · ')}` : '';
  return `Run AI-Rewire${detail} (Ctrl+Shift+B)`;
}

export function renderAIRewireButtonHtml(
  state: UIState,
  variant: 'toolbar' | 'popover'
): string {
  const ai = state.aiRewire;
  const running = Boolean(ai?.running);
  const available = ai ? ai.available : true;
  const tooltip = formatAIRewireTooltip(ai, state.now);

  const dotClass = running
    ? 'is-running'
    : !available
      ? 'is-missing'
      : ai
        ? 'is-ready'
        : 'is-idle';

  const label = variant === 'toolbar' ? 'AI-Rewire' : 'Rewire';
  const cls =
    variant === 'toolbar'
      ? `toolbar-rewire-btn${running ? ' is-spinning is-running' : ''}${!available ? ' is-missing' : ''}`
      : `popover-rewire-btn${running ? ' is-spinning is-running' : ''}${!available ? ' is-missing' : ''}`;

  return `<button
    type="button"
    class="${cls}"
    data-action="ai-rewire-run"
    ${running ? 'disabled aria-busy="true"' : 'aria-busy="false"'}
    title="${escapeHtml(tooltip)}"
    aria-label="${escapeHtml(tooltip)}"
  >
    ${uiIcon('brain', variant === 'toolbar' ? 14 : 13)}
    <span class="rewire-btn-label">${label}</span>
    <span class="rewire-status-dot ${dotClass}" aria-hidden="true"></span>
  </button>`;
}
