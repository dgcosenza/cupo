import { getAccountIdentity } from './catalog';
import type {
  AgentAccount,
  AppSettings,
  ClockFormat,
  Forecast,
  ForecastOutlook,
  HistoryPoint,
  ManualWindow,
  QuotaWindow,
  Severity,
  SnapshotStatus,
  UsageDisplayMode,
  UsageSnapshot,
  WindowKind,
} from './types';

export const SEVERITY_COLORS: Record<Severity, string> = {
  normal: '#30d158',
  elevated: '#ffd60a',
  warning: '#ff9f0a',
  critical: '#ff453a',
  exhausted: '#ff453a',
};

export const WINDOW_NOTES = {
  disabled: 'Not applicable right now',
  notStarted: 'Starts with your next request',
  notEntered: 'Not entered yet',
  resetSinceReading: 'Reset since the last reading',
  outdatedManual: 'Not updated since the last reset',
} as const;

export function clampUnit(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.min(1, Math.max(0, value));
}

export function severityForUsedFraction(usedFraction: number): Severity {
  const value = clampUnit(usedFraction);
  if (value < 0.6) return 'normal';
  if (value < 0.8) return 'elevated';
  if (value < 0.9) return 'warning';
  if (value < 0.995) return 'critical';
  return 'exhausted';
}

export function severityRank(severity: Severity): number {
  switch (severity) {
    case 'normal':
      return 0;
    case 'elevated':
      return 1;
    case 'warning':
      return 2;
    case 'critical':
      return 3;
    case 'exhausted':
      return 4;
  }
}

export function severityColor(severity: Severity): string {
  return SEVERITY_COLORS[severity];
}

export function windowReportsUsage(w: QuotaWindow): boolean {
  return !w.isDisabled && w.reading === 'current';
}

export function severityForWindow(w: QuotaWindow): Severity | null {
  if (!windowReportsUsage(w)) return null;
  return severityForUsedFraction(w.usedFraction);
}

/** Exact port of PercentFormatter.percent */
export function formatPercent(fraction: number): string {
  const value = clampUnit(fraction);
  if (value <= 0) return '0%';
  if (value >= 1) return '100%';
  const points = Math.round(value * 100);
  if (points <= 0) return '<1%';
  if (points >= 100) return '>99%';
  return `${points}%`;
}

/** Exact port of PercentFormatter.headline */
export function formatHeadline(
  w: QuotaWindow,
  mode: UsageDisplayMode
): { value: string; caption: string } {
  if (!windowReportsUsage(w)) return { value: '—', caption: '' };
  const used = clampUnit(w.usedFraction);
  if (mode === 'remaining') {
    const remaining = 1 - used;
    const value = used > 0 && remaining >= 1 ? '>99%' : formatPercent(remaining);
    return { value, caption: 'left' };
  }
  return { value: formatPercent(used), caption: 'used' };
}

/** Exact port of ResetInstant.rounded — nearest whole minute */
export function roundResetInstant(date: Date): Date {
  const ms = date.getTime();
  return new Date(Math.round(ms / 60_000) * 60_000);
}

export function parseDate(iso?: string | null): Date | null {
  if (!iso) return null;
  const trimmed = iso.trim();
  if (!trimmed) return null;
  let d = new Date(trimmed);
  if (!Number.isFinite(d.getTime()) && /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}/.test(trimmed)) {
    d = new Date(trimmed.replace(' ', 'T'));
  }
  return Number.isFinite(d.getTime()) ? d : null;
}

/** Exact port of QuotaWindow.projected(at:) */
export function projectWindow(w: QuotaWindow, now: Date): QuotaWindow {
  const resetsAt = parseDate(w.resetsAt);
  if (!resetsAt || resetsAt.getTime() > now.getTime()) return w;
  let nextReset: string | null = null;
  if (
    w.duration &&
    Number.isFinite(w.duration) &&
    w.duration > 0 &&
    (w.kind === 'daily' || w.kind === 'weekly')
  ) {
    const elapsedSec = (now.getTime() - resetsAt.getTime()) / 1000;
    const stepSec = (Math.floor(elapsedSec / w.duration) + 1) * w.duration;
    if (Number.isFinite(stepSec)) {
      nextReset = new Date(resetsAt.getTime() + stepSec * 1000).toISOString();
    }
  }
  return {
    ...w,
    usedFraction: 0,
    resetsAt: nextReset,
    tokensUsed: null,
    tokenBreakdown: null,
    estimatedTokensLeft: null,
    tokensLeftIsExact: false,
    reading: w.reading === 'current' ? 'outdated' : w.reading,
    note: w.reading === 'current' ? WINDOW_NOTES.resetSinceReading : w.note,
  };
}

function twoDigits(n: number): string {
  return n < 10 ? `0${n}` : String(n);
}

/** Exact port of CountdownFormatter.string */
export function formatCountdown(now: Date, target: Date, style: 'compact' | 'spoken' = 'compact'): string {
  const diffSec = (target.getTime() - now.getTime()) / 1000;
  if (!Number.isFinite(diffSec) || diffSec <= 0) return 'now';
  const seconds = Math.ceil(Math.min(diffSec, 1e12));

  if (style === 'compact') {
    if (seconds < 60) return `${seconds}s`;
    if (seconds < 3600) return `${Math.floor(seconds / 60)}m ${twoDigits(seconds % 60)}s`;
    if (seconds < 86_400) {
      return `${Math.floor(seconds / 3600)}h ${twoDigits(Math.floor((seconds % 3600) / 60))}m`;
    }
    return `${Math.floor(seconds / 86_400)}d ${twoDigits(Math.floor((seconds % 86_400) / 3600))}h`;
  }

  if (seconds < 60) return seconds === 1 ? '1 second' : `${seconds} seconds`;
  if (seconds < 3600) {
    const m = Math.floor(seconds / 60);
    return m === 1 ? '1 minute' : `${m} minutes`;
  }
  if (seconds < 86_400) {
    const h = Math.floor(seconds / 3600);
    const m = Math.floor((seconds % 3600) / 60);
    const hPart = h === 1 ? '1 hour' : `${h} hours`;
    if (m === 0) return hPart;
    const mPart = m === 1 ? '1 minute' : `${m} minutes`;
    return `${hPart} ${mPart}`;
  }
  const d = Math.floor(seconds / 86_400);
  const h = Math.floor((seconds % 86_400) / 3600);
  const dPart = d === 1 ? '1 day' : `${d} days`;
  if (h === 0) return dPart;
  const hPart = h === 1 ? '1 hour' : `${h} hours`;
  return `${dPart} ${hPart}`;
}

export function usesTwelveHourClock(clockFormat: ClockFormat): boolean {
  if (clockFormat === 'twelveHour') return true;
  if (clockFormat === 'twentyFourHour') return false;
  try {
    const resolved = new Intl.DateTimeFormat(undefined, { hour: 'numeric' }).resolvedOptions();
    if (resolved.hourCycle) {
      return resolved.hourCycle === 'h11' || resolved.hourCycle === 'h12';
    }
    return Boolean(resolved.hour12);
  } catch {
    return true;
  }
}

export function formatClockTime(date: Date, clockFormat: ClockFormat): string {
  const twelve = usesTwelveHourClock(clockFormat);
  const h = date.getHours();
  const m = twoDigits(date.getMinutes());
  if (twelve) {
    const period = h >= 12 ? 'PM' : 'AM';
    const hour12 = h % 12 === 0 ? 12 : h % 12;
    return `${hour12}:${m} ${period}`;
  }
  return `${twoDigits(h)}:${m}`;
}

const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const SHORT_MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function startOfLocalDay(d: Date): number {
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
}

/** Exact port of ResetDescriber.absolute */
export function formatResetAbsolute(instant: Date, now: Date, clockFormat: ClockFormat): string {
  const date = roundResetInstant(instant);
  const dayOffset = Math.round((startOfLocalDay(date) - startOfLocalDay(now)) / 86_400_000);
  const clock = formatClockTime(date, clockFormat);
  if (dayOffset === 0) return `Today ${clock}`;
  if (dayOffset === 1) return `Tomorrow ${clock}`;
  if (dayOffset >= 2 && dayOffset <= 6) return `${WEEKDAYS[date.getDay()]} ${clock}`;
  return `${date.getDate()} ${SHORT_MONTHS[date.getMonth()]} ${clock}`;
}

/** Exact port of ResetDescriber.line */
export function formatResetLine(w: QuotaWindow, now: Date): string {
  if (w.isDisabled) return WINDOW_NOTES.disabled;
  const reset = parseDate(w.resetsAt);
  if (reset) {
    const rounded = roundResetInstant(reset);
    if (rounded.getTime() <= now.getTime()) return 'Resets now';
    return `Resets in ${formatCountdown(now, rounded, 'compact')}`;
  }
  if (w.reading === 'current' && clampUnit(w.usedFraction) <= 0) {
    return WINDOW_NOTES.notStarted;
  }
  return 'Reset time unknown';
}

/** Exact port of AgeFormatter.string */
export function formatAge(date: Date, now: Date): string {
  const ageSec = (now.getTime() - date.getTime()) / 1000;
  if (ageSec < -60) return 'an unknown time ago';
  if (ageSec < 60) return 'just now';
  const minutes = Math.floor(Math.min(ageSec, 1e12) / 60);
  if (minutes < 60) return `${minutes}m ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h ago`;
  return `${Math.floor(hours / 24)}d ago`;
}

/** Exact port of TokenFormatter.string — 3 significant digits + unit */
export function formatTokens(count: number): string {
  if (!Number.isFinite(count) || count <= 0) return '0';
  const roundedInt = Math.round(count);
  if (roundedInt < 1000) return String(roundedInt);
  const units: Array<{ threshold: number; letter: string }> = [
    { threshold: 1e12, letter: 'T' },
    { threshold: 1e9, letter: 'B' },
    { threshold: 1e6, letter: 'M' },
    { threshold: 1e3, letter: 'k' },
  ];
  for (let i = 0; i < units.length; i++) {
    const u = units[i];
    if (roundedInt >= u.threshold) {
      const scaled = roundedInt / u.threshold;
      const decimals = scaled >= 100 ? 0 : scaled >= 10 ? 1 : 2;
      let text = scaled.toFixed(decimals);
      if (decimals > 0) {
        text = text.replace(/\.?0+$/, '');
      }
      if (text === '1000' && i > 0) {
        return `1${units[i - 1].letter}`;
      }
      return `${text}${u.letter}`;
    }
  }
  return String(roundedInt);
}

export function formatTokenLine(w: QuotaWindow, hostLabel = 'this machine'): string | null {
  if (w.isDisabled || w.reading !== 'current' || !w.tokensUsed || w.tokensUsed <= 0) {
    return null;
  }
  const usedText = formatTokens(w.tokensUsed);
  if (w.estimatedTokensLeft == null) {
    return `${usedText} tokens used on ${hostLabel}`;
  }
  const leftText = formatTokens(w.estimatedTokensLeft);
  if (w.tokensLeftIsExact) {
    return `${leftText} tokens left · ${usedText} used on ${hostLabel}`;
  }
  return `≈ ${leftText} tokens left · ${usedText} used on ${hostLabel}`;
}

export interface WindowPresentation {
  title: string;
  value: string;
  caption: string;
  statusLine: string;
  resetLine: string | null;
  absoluteTime: string | null;
  usedFraction: number;
  gaugeFraction: number;
  isDisabled: boolean;
  hasReading: boolean;
  tokenLine: string | null;
  headlineColor: string | null; // null means primary text color
  gaugeColor: string;
  gaugeTrackColor: string | null;
  mode: UsageDisplayMode;
  projected: QuotaWindow;
}

export function presentWindow(
  window: QuotaWindow,
  mode: UsageDisplayMode,
  clockFormat: ClockFormat,
  now: Date,
  hostLabel = 'this machine'
): WindowPresentation {
  const shown = projectWindow(window, now);
  const hasReading = shown.reading === 'current';
  const headline = hasReading ? formatHeadline(shown, mode) : { value: '—', caption: '' };
  const nonBlankNote = shown.note?.trim() || null;
  const showsNoteFirst = !hasReading && !shown.isDisabled && nonBlankNote != null;

  let statusLine: string;
  let resetLine: string | null = null;
  if (showsNoteFirst) {
    statusLine = nonBlankNote!;
    resetLine = shown.resetsAt ? formatResetLine(shown, now) : null;
  } else if (!shown.resetsAt && nonBlankNote) {
    statusLine = nonBlankNote;
  } else {
    statusLine = formatResetLine(shown, now);
  }

  const resetDate = parseDate(shown.resetsAt);
  const absoluteTime =
    !shown.isDisabled && resetDate ? formatResetAbsolute(resetDate, now, clockFormat) : null;

  const usedFraction = hasReading ? clampUnit(shown.usedFraction) : 0;
  const gaugeFraction = hasReading
    ? clampUnit(mode === 'remaining' ? 1 - shown.usedFraction : shown.usedFraction)
    : 0;

  const severity =
    hasReading && !shown.isDisabled ? severityForUsedFraction(usedFraction) : null;

  const headlineColor =
    mode === 'remaining' && severity ? severityColor(severity) : null;

  const gaugeColor = severity ? severityColor(severity) : 'var(--text-secondary)';

  const gaugeTrackColor =
    mode === 'remaining' && hasReading && !shown.isDisabled && usedFraction >= 0.995
      ? SEVERITY_COLORS.exhausted
      : null;

  return {
    title: shown.title,
    value: headline.value,
    caption: headline.caption,
    statusLine,
    resetLine,
    absoluteTime,
    usedFraction,
    gaugeFraction,
    isDisabled: shown.isDisabled,
    hasReading,
    tokenLine: hasReading && !shown.isDisabled ? formatTokenLine(shown, hostLabel) : null,
    headlineColor,
    gaugeColor,
    gaugeTrackColor,
    mode,
    projected: shown,
  };
}

const KIND_RANK: Record<WindowKind, number> = {
  fiveHour: 0,
  daily: 1,
  weekly: 2,
  monthly: 3,
  custom: 4,
};

export interface WindowGroup {
  id: string;
  name: string | null;
  windows: QuotaWindow[];
}

export function groupWindows(windows: QuotaWindow[]): WindowGroup[] {
  const order: Array<string | null> = [];
  const members = new Map<string | null, QuotaWindow[]>();
  for (const w of windows) {
    const name = w.group?.trim() ? w.group.trim() : null;
    if (!members.has(name)) {
      order.push(name);
      members.set(name, []);
    }
    members.get(name)!.push(w);
  }
  return order.map((name) => {
    const list = (members.get(name) ?? [])
      .map((w, idx) => ({ w, idx }))
      .sort((a, b) => KIND_RANK[a.w.kind] - KIND_RANK[b.w.kind] || a.idx - b.idx)
      .map((x) => x.w);
    return {
      id: name ? `group:${name}` : 'ungrouped',
      name,
      windows: list,
    };
  });
}

export function isMoreConstrained(lhs: QuotaWindow, rhs: QuotaWindow): boolean {
  const lu = clampUnit(lhs.usedFraction);
  const ru = clampUnit(rhs.usedFraction);
  if (lu !== ru) return lu > ru;
  const lr = parseDate(lhs.resetsAt);
  const rr = parseDate(rhs.resetsAt);
  if (!lr) return false;
  if (!rr) return true;
  return lr.getTime() < rr.getTime();
}

export function mostConstrainedWindow(windows: QuotaWindow[]): QuotaWindow | null {
  let best: QuotaWindow | null = null;
  for (const w of windows) {
    if (!windowReportsUsage(w)) continue;
    if (!best || isMoreConstrained(w, best)) {
      best = w;
    }
  }
  return best;
}

export function nextResetWindow(windows: QuotaWindow[], now: Date): QuotaWindow | null {
  let best: QuotaWindow | null = null;
  let bestMs = Infinity;
  for (const w of windows) {
    if (!windowReportsUsage(w) || w.usedFraction <= 0) continue;
    const r = parseDate(w.resetsAt);
    if (!r || r.getTime() <= now.getTime()) continue;
    if (r.getTime() < bestMs) {
      best = w;
      bestMs = r.getTime();
    }
  }
  return best;
}

/** Exact port of Forecast.make */
export function computeForecast(
  window: QuotaWindow,
  history: HistoryPoint[],
  now: Date,
  readingDate?: Date | null
): Forecast {
  if (!windowReportsUsage(window)) {
    return {
      outlook: 'notEnoughData',
      burnPerHour: null,
      projectedUsedAtReset: null,
      runsOutAt: null,
      elapsedFraction: null,
      notStarted: false,
    };
  }
  if (!window.resetsAt && window.note === WINDOW_NOTES.notStarted) {
    return {
      outlook: 'notEnoughData',
      burnPerHour: null,
      projectedUsedAtReset: null,
      runsOutAt: null,
      elapsedFraction: null,
      notStarted: true,
    };
  }
  const resetsAt = parseDate(window.resetsAt);
  if (!resetsAt || resetsAt.getTime() <= now.getTime()) {
    return {
      outlook: 'notEnoughData',
      burnPerHour: null,
      projectedUsedAtReset: null,
      runsOutAt: null,
      elapsedFraction: null,
      notStarted: false,
    };
  }
  const anchor = readingDate && readingDate.getTime() < now.getTime() ? readingDate : now;
  const used = clampUnit(window.usedFraction);
  const duration =
    window.duration && Number.isFinite(window.duration) && window.duration > 0
      ? window.duration
      : null;
  const elapsed = duration
    ? clampUnit(1 - (resetsAt.getTime() - now.getTime()) / 1000 / duration)
    : null;

  if (used >= 0.995) {
    return {
      outlook: 'exhausted',
      burnPerHour: null,
      projectedUsedAtReset: used,
      runsOutAt: null,
      elapsedFraction: elapsed,
      notStarted: false,
    };
  }

  // Compute burn rate
  const lookBackSec = duration ? Math.max(1800, Math.min(0.2 * duration, 86_400)) : 7200;
  // Require a longer history span on weekly/monthly windows (up to 1h) so a 1% integer
  // quantization tick over ~30m does not spike into a false "runs out in 3h" projection.
  const minHistorySpanSec = duration
    ? Math.min(3600, Math.max(600, 0.01 * duration))
    : 600;
  const cutoffMs = anchor.getTime() - lookBackSec * 1000;
  const periodToleranceMs = 120_000;
  const samples: Array<{ ts: number; used: number }> = [];
  for (const pt of history) {
    if (pt.windowId !== window.id) continue;
    if (!Number.isFinite(pt.usedFraction)) continue;
    const ts = parseDate(pt.timestamp)?.getTime();
    const pr = parseDate(pt.resetsAt)?.getTime();
    if (ts == null || pr == null) continue;
    if (ts > anchor.getTime() || ts < cutoffMs) continue;
    if (Math.abs(pr - resetsAt.getTime()) > periodToleranceMs) continue;
    samples.push({ ts, used: clampUnit(pt.usedFraction) });
  }
  samples.push({ ts: anchor.getTime(), used });
  samples.sort((a, b) => a.ts - b.ts);

  let rate: number | null = null;
  if (samples.length >= 2) {
    const oldest = samples[0];
    const spanSec = (anchor.getTime() - oldest.ts) / 1000;
    if (spanSec >= minHistorySpanSec) {
      rate = (used - oldest.used) / (spanSec / 3600);
    }
  }
  if (rate == null && duration) {
    const startMs = resetsAt.getTime() - duration * 1000;
    const sinceStartSec = (anchor.getTime() - startMs) / 1000;
    if (sinceStartSec >= 0.05 * duration) {
      rate = used / (sinceStartSec / 3600);
    }
  }

  if (rate == null) {
    return {
      outlook: 'notEnoughData',
      burnPerHour: null,
      projectedUsedAtReset: null,
      runsOutAt: null,
      elapsedFraction: elapsed,
      notStarted: false,
    };
  }
  if (!Number.isFinite(rate) || rate <= 0) {
    return {
      outlook: 'idle',
      burnPerHour: 0,
      projectedUsedAtReset: used,
      runsOutAt: null,
      elapsedFraction: elapsed,
      notStarted: false,
    };
  }

  const hoursRemaining = (resetsAt.getTime() - anchor.getTime()) / 3_600_000;
  if (hoursRemaining <= 0) {
    return {
      outlook: 'notEnoughData',
      burnPerHour: rate,
      projectedUsedAtReset: null,
      runsOutAt: null,
      elapsedFraction: elapsed,
      notStarted: false,
    };
  }

  const projected = used + rate * hoursRemaining;
  if (projected < 1) {
    return {
      outlook: projected >= 0.85 ? 'tight' : 'onTrack',
      burnPerHour: rate,
      projectedUsedAtReset: projected,
      runsOutAt: null,
      elapsedFraction: elapsed,
      notStarted: false,
    };
  }

  const secUntilExhausted = ((1 - used) / rate) * 3600;
  const runsOutAt =
    Number.isFinite(secUntilExhausted) && secUntilExhausted >= 0
      ? new Date(anchor.getTime() + secUntilExhausted * 1000)
      : null;

  if (runsOutAt && runsOutAt.getTime() >= resetsAt.getTime()) {
    return {
      outlook: 'tight',
      burnPerHour: rate,
      projectedUsedAtReset: 0.999,
      runsOutAt: null,
      elapsedFraction: elapsed,
      notStarted: false,
    };
  }

  return {
    outlook: 'willRunOut',
    burnPerHour: rate,
    projectedUsedAtReset: projected,
    runsOutAt,
    elapsedFraction: elapsed,
    notStarted: false,
  };
}

export function forecastSummary(forecast: Forecast, now: Date): string {
  if (forecast.notStarted) return 'Nothing used yet';
  switch (forecast.outlook) {
    case 'notEnoughData':
      return 'Not enough history to forecast yet';
    case 'idle':
      return 'No recent usage';
    case 'onTrack':
    case 'tight':
      if (forecast.projectedUsedAtReset == null) return 'Not enough history to forecast yet';
      return `On pace to reach ${formatPercent(forecast.projectedUsedAtReset)} by the reset`;
    case 'willRunOut':
      if (!forecast.runsOutAt) return 'At this pace it runs out before the reset';
      if (forecast.runsOutAt.getTime() <= now.getTime()) {
        return 'At this pace it may already have run out';
      }
      return `At this pace it runs out in ${formatCountdown(now, forecast.runsOutAt, 'compact')}, before the reset`;
    case 'exhausted':
      return 'Limit reached';
  }
}

export function formatForecastFooter(
  w: QuotaWindow,
  windowCount: number,
  sentence: string,
  namesWindow = true
): string {
  if (!namesWindow) return sentence;
  const group = w.group?.trim();
  if (group) return `${group} · ${w.title} · ${sentence}`;
  if (windowCount > 1) return `${w.title} · ${sentence}`;
  return sentence;
}

export function forecastOutlookIcon(outlook: ForecastOutlook): string {
  switch (outlook) {
    case 'notEnoughData':
      return 'clock';
    case 'idle':
      return 'moon';
    case 'onTrack':
      return 'trendUp';
    case 'tight':
      return 'alertCircle';
    case 'willRunOut':
      return 'flame';
    case 'exhausted':
      return 'octagonX';
  }
}

export interface AttentionItem {
  accountId: string;
  accountName: string;
  windowTitle: string | null;
  reason: string;
}

export interface UpcomingReset {
  accountName: string;
  windowTitle: string;
  date: Date;
}

export interface OverviewSummaryData {
  trackedCount: number;
  attentionCount: number;
  attentionItems: AttentionItem[];
  nextReset: UpcomingReset | null;
}

export function computeOverviewSummary(
  accounts: AgentAccount[],
  snapshots: Record<string, UsageSnapshot>,
  now: Date
): OverviewSummaryData {
  const enabled = accounts.filter((a) => a.isEnabled);
  let attentionCount = 0;
  const attentionItems: AttentionItem[] = [];
  let nextReset: UpcomingReset | null = null;

  for (const account of enabled) {
    const snap = snapshots[account.id];
    const windows = (snap?.windows ?? []).map((w) => projectWindow(w, now));
    const constrained = mostConstrainedWindow(windows);
    const constrainedSev = constrained ? severityForWindow(constrained) : null;
    const isWarn = constrainedSev != null && severityRank(constrainedSev) >= severityRank('warning');
    const badStatus = snap != null && snap.status.kind !== 'ok';

    if (badStatus || isWarn) {
      attentionCount += 1;
      if (badStatus && snap) {
        attentionItems.push({
          accountId: account.id,
          accountName: account.name,
          windowTitle: null,
          reason: statusReason(snap.status),
        });
      } else if (constrained && isWarn) {
        attentionItems.push({
          accountId: account.id,
          accountName: account.name,
          windowTitle: constrained.title,
          reason: `${Math.round(clampUnit(constrained.usedFraction) * 100)}% used`,
        });
      }
    }

    const candidate = nextResetWindow(windows, now);
    const cDate = candidate ? parseDate(candidate.resetsAt) : null;
    if (candidate && cDate && (!nextReset || cDate.getTime() < nextReset.date.getTime())) {
      nextReset = {
        accountName: account.name,
        windowTitle: candidate.title,
        date: cDate,
      };
    }
  }

  return {
    trackedCount: enabled.length,
    attentionCount,
    attentionItems,
    nextReset,
  };
}

export function statusReason(status: SnapshotStatus): string {
  switch (status.kind) {
    case 'ok':
      return '';
    case 'needsAuthentication':
      return 'Needs sign-in';
    case 'unavailable':
      return 'Unavailable';
    case 'failed':
      return status.message?.trim() || 'Could not update';
  }
}

export interface MenuBarSummaryData {
  usedFraction: number | null;
  text: string | null;
  severity: Severity;
  accountName: string | null;
  windowTitle: string | null;
}

export function computeMenuBarSummary(
  accounts: AgentAccount[],
  snapshots: Record<string, UsageSnapshot>,
  settings: AppSettings,
  now: Date
): MenuBarSummaryData {
  const enabled = accounts.filter((a) => a.isEnabled);
  const pool =
    settings.menuBarStyle === 'pinnedAccount' && settings.menuBarAccountId
      ? enabled.filter((a) => a.id === settings.menuBarAccountId)
      : enabled;
  const searchPool = pool.length > 0 ? pool : enabled;

  let best: { account: AgentAccount; window: QuotaWindow } | null = null;
  for (const account of searchPool) {
    const windows = (snapshots[account.id]?.windows ?? []).map((w) => projectWindow(w, now));
    const w = mostConstrainedWindow(windows);
    if (!w) continue;
    if (!best || isMoreConstrained(w, best.window)) {
      best = { account, window: w };
    }
  }
  if (!best) {
    return {
      usedFraction: null,
      text: null,
      severity: 'normal',
      accountName: null,
      windowTitle: null,
    };
  }
  const headline = formatHeadline(best.window, settings.displayMode);
  return {
    usedFraction: clampUnit(best.window.usedFraction),
    text: settings.menuBarStyle === 'iconOnly' ? null : headline.value,
    severity: severityForWindow(best.window) ?? 'normal',
    accountName: best.account.name,
    windowTitle: best.window.title,
  };
}

/** Accent- and case-insensitive search folding matching AgentSearch.swift */
export function foldSearch(text: string): string {
  return text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .trim();
}

export function filterAccounts(accounts: AgentAccount[], query: string): AgentAccount[] {
  const folded = foldSearch(query);
  if (!folded) return accounts;
  return accounts.filter((account) => {
    const identity = getAccountIdentity(account);
    const haystack = foldSearch(`${account.name} ${identity.displayName} ${identity.vendor}`);
    return haystack.includes(folded);
  });
}

export function formatAgentSubtitle(
  account: AgentAccount,
  snapshot: UsageSnapshot | undefined,
  now: Date
): string {
  const identity = getAccountIdentity(account);
  if (!account.isEnabled) return 'Paused';
  if (!snapshot) return identity.vendor;
  if (snapshot.source === 'demo') {
    if (snapshot.status.kind !== 'ok') {
      const ref = parseDate(snapshot.lastSuccessAt);
      return ref ? `${identity.vendor} · Last updated ${formatAge(ref, now)}` : identity.vendor;
    }
    return 'Demo data';
  }
  const effective = parseDate(snapshot.dataAsOf ?? snapshot.lastSuccessAt);
  if (snapshot.status.kind !== 'ok') {
    return effective
      ? `${identity.vendor} · Last updated ${formatAge(effective, now)}`
      : identity.vendor;
  }
  if (snapshot.source === 'localCache') {
    return effective
      ? `From the app’s local cache · as of ${formatAge(effective, now)}`
      : 'From the app’s local cache';
  }
  if (snapshot.source === 'manual') {
    return effective ? `Entered by you · ${formatAge(effective, now)}` : 'Tracked by hand';
  }
  return effective ? `${identity.vendor} · Updated ${formatAge(effective, now)}` : identity.vendor;
}

export function formatLatestOverviewUpdate(
  snapshots: Record<string, UsageSnapshot>,
  now: Date
): string {
  let latest: Date | null = null;
  for (const snap of Object.values(snapshots)) {
    const d = parseDate(snap.lastSuccessAt ?? snap.fetchedAt);
    if (d && (!latest || d.getTime() > latest.getTime())) {
      latest = d;
    }
  }
  if (!latest) return 'Waiting for first reading';
  return `Updated ${formatAge(latest, now)}`;
}

/** Manual window period helpers matching ManualWindow in Models.swift */
export function manualWindowHasEntered(w: ManualWindow): boolean {
  const d = parseDate(w.usedUpdatedAt);
  return d != null && d.getFullYear() > 1971;
}

export function buildDiagnosticsText(
  account: AgentAccount,
  snapshot: UsageSnapshot | undefined,
  version: string,
  now: Date
): string {
  const identity = getAccountIdentity(account);
  const lines = [
    'Cupo diagnostics',
    `Version: ${version}`,
    `Generated: ${now.toISOString()}`,
    '',
    `Agent: ${account.name}`,
    `Provider: ${account.provider} (${identity.vendor})`,
    `Tracked: ${account.isEnabled ? 'enabled' : 'paused'}`,
    `Status: ${snapshot ? (snapshot.status.kind === 'ok' ? 'OK' : `${snapshot.status.kind} — ${snapshot.status.message ?? ''}`) : 'never read'}`,
  ];
  if (snapshot?.planName) lines.push(`Plan: ${snapshot.planName}`);
  if (snapshot) {
    lines.push(`Source: ${snapshot.source}`);
    lines.push(`Fetched: ${snapshot.fetchedAt}`);
    lines.push(`Last success: ${snapshot.lastSuccessAt ?? 'none'}`);
  } else {
    lines.push('Source: never read');
  }
  const windows = (snapshot?.windows ?? []).map((w) => projectWindow(w, now));
  lines.push(`Windows (${windows.length}):`);
  for (const w of windows) {
    const used = `${(clampUnit(w.usedFraction) * 100).toFixed(1)}%`;
    const left = `${((1 - clampUnit(w.usedFraction)) * 100).toFixed(1)}%`;
    const state = w.isDisabled ? 'disabled' : w.reading === 'current' ? 'current' : 'no current reading';
    lines.push(`- ${w.id} | ${w.title} | used ${used} | left ${left} | resets ${w.resetsAt ?? 'unknown'} | ${state}`);
  }
  lines.push('', 'No sign-in token, account label or note is included.');
  return lines.join('\n') + '\n';
}

export function escapeHtml(str: string): string {
  return str
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}
