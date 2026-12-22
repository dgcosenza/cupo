import { describe, expect, it } from 'vitest';
import { DemoBackend } from '../demo';
import {
  computeForecast,
  computeOverviewSummary,
  filterAccounts,
  forecastSummary,
  formatCountdown,
  formatHeadline,
  formatPercent,
  formatResetAbsolute,
  formatTokenLine,
  formatTokens,
  parseDate,
  presentWindow,
  projectWindow,
  SEVERITY_COLORS,
  severityColor,
  severityForUsedFraction,
} from '../format';
import type { AgentAccount, QuotaWindow } from '../types';

function makeWindow(overrides: Partial<QuotaWindow> = {}): QuotaWindow {
  return {
    id: 'five_hour',
    kind: 'fiveHour',
    title: '5-hour window',
    usedFraction: 0.42,
    resetsAt: '2026-12-22T15:00:00Z',
    duration: 5 * 3600,
    isDisabled: false,
    tokensLeftIsExact: false,
    reading: 'current',
    ...overrides,
  };
}

describe('Severity mapping', () => {
  it('matches macOS SeverityStyle thresholds and exact hex colors', () => {
    expect(severityForUsedFraction(0)).toBe('normal');
    expect(severityForUsedFraction(0.599)).toBe('normal');
    expect(severityForUsedFraction(0.6)).toBe('elevated');
    expect(severityForUsedFraction(0.799)).toBe('elevated');
    expect(severityForUsedFraction(0.8)).toBe('warning');
    expect(severityForUsedFraction(0.899)).toBe('warning');
    expect(severityForUsedFraction(0.9)).toBe('critical');
    expect(severityForUsedFraction(0.994)).toBe('critical');
    expect(severityForUsedFraction(0.995)).toBe('exhausted');
    expect(severityForUsedFraction(1.2)).toBe('exhausted');

    expect(severityColor('normal')).toBe('#30d158');
    expect(severityColor('elevated')).toBe('#ffd60a');
    expect(severityColor('warning')).toBe('#ff9f0a');
    expect(severityColor('critical')).toBe('#ff453a');
    expect(severityColor('exhausted')).toBe('#ff453a');
  });
});

describe('PercentFormatter & WindowPresentation', () => {
  it('never fakes 0% or 100% by rounding', () => {
    expect(formatPercent(0)).toBe('0%');
    expect(formatPercent(0.002)).toBe('<1%');
    expect(formatPercent(0.42)).toBe('42%');
    expect(formatPercent(0.998)).toBe('>99%');
    expect(formatPercent(1)).toBe('100%');
  });

  it('produces em-dash with empty caption for disabled or missing reading windows', () => {
    expect(formatHeadline(makeWindow({ isDisabled: true }), 'remaining')).toEqual({
      value: '—',
      caption: '',
    });
    expect(formatHeadline(makeWindow({ reading: 'missing' }), 'used')).toEqual({
      value: '—',
      caption: '',
    });
    expect(formatHeadline(makeWindow({ usedFraction: 0.42 }), 'remaining')).toEqual({
      value: '58%',
      caption: 'left',
    });
    expect(formatHeadline(makeWindow({ usedFraction: 0.42 }), 'used')).toEqual({
      value: '42%',
      caption: 'used',
    });
  });

  it('paints exhausted remaining-mode ring track red at 0% left', () => {
    const now = new Date('2026-12-22T12:00:00Z');
    const p = presentWindow(makeWindow({ usedFraction: 1 }), 'remaining', 'twentyFourHour', now);
    expect(p.value).toBe('0%');
    expect(p.headlineColor).toBe(SEVERITY_COLORS.exhausted);
    expect(p.gaugeTrackColor).toBe(SEVERITY_COLORS.exhausted);
  });

  it('uses consistent severity threshold colors in remaining mode (7% left red, 36% left yellow)', () => {
    const now = new Date('2026-12-22T12:00:00Z');
    const healthy = presentWindow(makeWindow({ usedFraction: 0.25 }), 'remaining', 'twentyFourHour', now);
    expect(healthy.value).toBe('75%');
    expect(healthy.gaugeColor).toBe('#30d158');
    expect(healthy.headlineColor).toBe('#30d158');

    const elevated = presentWindow(makeWindow({ usedFraction: 0.64 }), 'remaining', 'twentyFourHour', now);
    expect(elevated.value).toBe('36%');
    expect(elevated.gaugeColor).toBe('#ffd60a');
    expect(elevated.headlineColor).toBe('#ffd60a');

    const warning = presentWindow(makeWindow({ usedFraction: 0.85 }), 'remaining', 'twentyFourHour', now);
    expect(warning.value).toBe('15%');
    expect(warning.gaugeColor).toBe('#ff9f0a');
    expect(warning.headlineColor).toBe('#ff9f0a');

    const critical = presentWindow(makeWindow({ usedFraction: 0.93 }), 'remaining', 'twentyFourHour', now);
    expect(critical.value).toBe('7%');
    expect(critical.gaugeColor).toBe('#ff453a');
    expect(critical.headlineColor).toBe('#ff453a');
  });

  it('parses both ISO-8601 and ai-rewire space-separated timestamps', () => {
    expect(parseDate('2026-12-22T15:26:00Z')).not.toBeNull();
    expect(parseDate('2026-12-22 15:26')).not.toBeNull();
    expect(parseDate('')).toBeNull();
  });
});

describe('Countdown, ResetDescriber, and Tokens', () => {
  it('formats compact and spoken countdowns identically to CountdownFormatter.swift', () => {
    const now = new Date('2026-12-22T12:00:00Z');
    expect(formatCountdown(now, now)).toBe('now');
    expect(formatCountdown(now, new Date(now.getTime() + 42_000))).toBe('42s');
    expect(formatCountdown(now, new Date(now.getTime() + 845_000))).toBe('14m 05s');
    expect(formatCountdown(now, new Date(now.getTime() + 7_740_000))).toBe('2h 09m');
    expect(formatCountdown(now, new Date(now.getTime() + 273_600_000))).toBe('3d 04h');
    expect(formatCountdown(now, new Date(now.getTime() + 3_660_000), 'spoken')).toBe(
      '1 hour 1 minute'
    );
  });

  it('formats 12-hour and 24-hour reset absolute times', () => {
    const now = new Date(2026, 11, 22, 10, 0, 0);
    const laterToday = new Date(2026, 11, 22, 17, 49, 0);
    const tomorrow = new Date(2026, 11, 23, 9, 5, 0);
    expect(formatResetAbsolute(laterToday, now, 'twelveHour')).toBe('Today 5:49 PM');
    expect(formatResetAbsolute(laterToday, now, 'twentyFourHour')).toBe('Today 17:49');
    expect(formatResetAbsolute(tomorrow, now, 'twentyFourHour')).toBe('Tomorrow 09:05');
  });

  it('formats token counts with 3 significant digits and builds token lines', () => {
    expect(formatTokens(950)).toBe('950');
    expect(formatTokens(1_240)).toBe('1.24k');
    expect(formatTokens(14_200_000)).toBe('14.2M');
    expect(formatTokens(3_090_000_000)).toBe('3.09B');

    const approx = formatTokenLine(
      makeWindow({ tokensUsed: 14_200_000, estimatedTokensLeft: 19_600_000, tokensLeftIsExact: false })
    );
    expect(approx).toBe('≈ 19.6M tokens left · 14.2M used on this machine');

    const exact = formatTokenLine(
      makeWindow({ tokensUsed: 4_300_000, estimatedTokensLeft: 700_000, tokensLeftIsExact: true })
    );
    expect(exact).toBe('700k tokens left · 4.3M used on this machine');
  });
});

describe('Window projection, Forecasting, Search, and Overview summary', () => {
  it('flips expired windows to outdated and rolls daily/weekly resets forward', () => {
    const past = makeWindow({
      kind: 'daily',
      resetsAt: '2026-12-22T10:00:00Z',
      duration: 86_400,
      usedFraction: 0.7,
    });
    const projected = projectWindow(past, new Date('2026-12-22T12:00:00Z'));
    expect(projected.reading).toBe('outdated');
    expect(projected.usedFraction).toBe(0);
    expect(projected.resetsAt).toBe('2026-12-23T10:00:00.000Z');
  });

  it('computes onTrack and willRunOut pace forecasts', () => {
    const now = new Date('2026-12-22T12:00:00Z');
    const wFast = makeWindow({
      usedFraction: 0.8,
      resetsAt: '2026-12-22T14:00:00Z',
      duration: 5 * 3600,
    });
    const fcFast = computeForecast(wFast, [], now);
    expect(fcFast.outlook).toBe('willRunOut');
    expect(forecastSummary(fcFast, now)).toContain('runs out in');

    const wSlow = makeWindow({
      usedFraction: 0.3,
      resetsAt: '2026-12-22T14:00:00Z',
      duration: 5 * 3600,
    });
    const fcSlow = computeForecast(wSlow, [], now);
    expect(fcSlow.outlook).toBe('onTrack');
    expect(forecastSummary(fcSlow, now)).toContain('On pace to reach 50%');
  });

  it('keeps Grok Bot and Grok Build weekly forecasts consistent despite 30m 1% quantization ticks', () => {
    const now = new Date('2026-12-22T16:50:00Z');
    const resetsAt = '2026-12-22T21:20:00Z'; // 4h 30m left on 7-day window
    const weekSec = 7 * 86_400;
    const w = makeWindow({
      id: 'weekly',
      kind: 'weekly',
      title: 'Weekly',
      usedFraction: 0.93,
      resetsAt,
      duration: weekSec,
    });
    const readingDate = new Date(now.getTime() - 29 * 60_000);
    const shortTickHistory = [
      {
        windowId: 'weekly',
        timestamp: new Date(readingDate.getTime() - 30 * 60_000).toISOString(),
        usedFraction: 0.92,
        resetsAt,
      },
      {
        windowId: 'weekly',
        timestamp: readingDate.toISOString(),
        usedFraction: Number.NaN,
        resetsAt,
      },
    ];
    const fcBot = computeForecast(w, shortTickHistory, now, readingDate);
    const fcBuild = computeForecast(w, [], now, now);
    expect(fcBot.outlook).toBe('tight');
    expect(fcBuild.outlook).toBe('tight');
    expect(forecastSummary(fcBot, now)).toContain('On pace to reach');
    expect(forecastSummary(fcBuild, now)).toContain('On pace to reach');
  });

  it('filters agents accent- and case-insensitively across name, provider, and vendor', () => {
    const list: AgentAccount[] = [
      {
        id: '1',
        name: 'Código Rápido',
        provider: 'manual',
        isEnabled: true,
        notes: '',
        settings: {},
        manualWindows: [],
        createdAt: '2026-12-01T00:00:00Z',
        sortIndex: 0,
      },
      {
        id: '2',
        name: 'Claude Code',
        provider: 'claudeCode',
        isEnabled: true,
        notes: '',
        settings: {},
        manualWindows: [],
        createdAt: '2026-12-01T00:00:00Z',
        sortIndex: 1,
      },
    ];
    expect(filterAccounts(list, 'codigo').map((a) => a.id)).toEqual(['1']);
    expect(filterAccounts(list, 'ANTHROPIC').map((a) => a.id)).toEqual(['2']);
  });

  it('computes Demo Mode overview KPIs matching macOS Cupo screenshots (12 tracked, 6 attention)', () => {
    const demo = new DemoBackend();
    const state = demo.getState();
    const summary = computeOverviewSummary(state.accounts, state.snapshots, new Date());
    expect(state.accounts.length).toBe(13);
    expect(summary.trackedCount).toBe(12); // Grok Build — Personal is paused
    expect(summary.attentionCount).toBe(6); // Codex 88%, Codex Team failed, Antigravity 100%, Gemini CLI auth, Grok Build 100%, OpenCode 86%
    expect(summary.nextReset).not.toBeNull();
  });
});
