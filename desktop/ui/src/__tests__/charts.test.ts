import { describe, expect, it } from 'vitest';
import {
  buildChartTicks,
  buildHistoryChartSeries,
  computeRingGeometry,
  renderHistoryChartHtml,
  renderUsageBarHtml,
  renderUsageRingSvg,
} from '../charts';
import type { HistoryPoint, QuotaWindow } from '../types';

describe('UsageRing SVG geometry', () => {
  it('computes exact circumference and dashOffset for 0%, 50%, 100%, and unknown', () => {
    const half = computeRingGeometry(108, 11, 0.5, true);
    expect(half.radius).toBeCloseTo(48.5, 4);
    expect(half.circumference).toBeCloseTo(2 * Math.PI * 48.5, 4);
    expect(half.dashOffset).toBeCloseTo(half.circumference * 0.5, 4);

    const full = computeRingGeometry(56, 6, 1.0, true);
    expect(full.dashOffset).toBeCloseTo(0, 4);

    const unknown = computeRingGeometry(56, 6, 0.75, false);
    expect(unknown.arcFraction).toBe(0);
    expect(unknown.dashOffset).toBeCloseTo(unknown.circumference, 4);
  });

  it('renders crisp SVG circles with rounded caps and respects disabled/track colors', () => {
    const svg = renderUsageRingSvg({
      fraction: 0.58,
      size: 108,
      lineWidth: 11,
      gaugeColor: '#30d158',
    });
    expect(svg).toContain('stroke="#30d158"');
    expect(svg).toContain('stroke-linecap="round"');
    expect(svg).toContain('rotate(-90 54 54)');

    const disabledSvg = renderUsageRingSvg({
      fraction: 0.4,
      size: 56,
      lineWidth: 6,
      isDisabled: true,
    });
    expect(disabledSvg).toContain('opacity:0.4');
  });

  it('renders UsageBar pill with clamped width', () => {
    const html = renderUsageBarHtml({ fraction: 0.62, gaugeColor: '#ff9f0a' });
    expect(html).toContain('width:62%');
    expect(html).toContain('background:#ff9f0a');

    const empty = renderUsageBarHtml({ fraction: 0.8, isUnknown: true });
    expect(empty).not.toContain('usage-bar-fill');
  });
});

describe('HistoryChart scaling, ticks, and SVG rendering', () => {
  const now = new Date('2026-12-22T12:00:00Z');
  const resetsAt = '2026-12-22T14:00:00Z';
  const win: QuotaWindow = {
    id: 'five_hour',
    kind: 'fiveHour',
    title: '5-hour window',
    usedFraction: 0.42,
    resetsAt,
    duration: 5 * 3600,
    isDisabled: false,
    tokensLeftIsExact: false,
    reading: 'current',
  };

  it('returns null when fewer than 2 samples exist', () => {
    const series = buildHistoryChartSeries(win, [], now);
    expect(series).toBeNull();
    const fallbackHtml = renderHistoryChartHtml({
      window: win,
      history: [],
      now,
      tintHex: '#D97757',
      clockFormat: 'twelveHour',
    });
    expect(fallbackHtml).toContain('History builds up as Cupo keeps refreshing.');
  });

  it('builds series with even pace and renders gradient area + dashed diagonal + legend', () => {
    const history: HistoryPoint[] = [
      { windowId: 'five_hour', timestamp: '2026-12-22T09:30:00Z', usedFraction: 0.05, resetsAt },
      { windowId: 'five_hour', timestamp: '2026-12-22T10:30:00Z', usedFraction: 0.18, resetsAt },
      { windowId: 'five_hour', timestamp: '2026-12-22T11:30:00Z', usedFraction: 0.34, resetsAt },
    ];
    const series = buildHistoryChartSeries(win, history, now);
    expect(series).not.toBeNull();
    expect(series!.points.length).toBe(4);
    expect(series!.pace).not.toBeNull();

    const html = renderHistoryChartHtml({
      window: win,
      history,
      now,
      tintHex: '#D97757',
      clockFormat: 'twelveHour',
    });
    expect(html).toContain('linearGradient');
    expect(html).toContain('stop-color="#D97757"');
    expect(html).toContain('chart-pace-line');
    expect(html).toContain('Even pace to reset');
    expect(html).toContain('100%');
    expect(html).toContain('50%');
    expect(html).toContain('0%');
  });

  it('caps X-axis ticks at 8 across 5-hour, weekly, and monthly spans', () => {
    const start = new Date(2026, 11, 22, 9, 0, 0).getTime();
    const fiveHrTicks = buildChartTicks(start, start + 5 * 3600 * 1000, 'twelveHour');
    expect(fiveHrTicks.length).toBeGreaterThan(0);
    expect(fiveHrTicks.length).toBeLessThanOrEqual(8);

    const weekTicks = buildChartTicks(start, start + 7 * 86_400 * 1000, 'twelveHour');
    expect(weekTicks.length).toBeGreaterThan(0);
    expect(weekTicks.length).toBeLessThanOrEqual(8);

    const monthTicks = buildChartTicks(start, start + 30 * 86_400 * 1000, 'twentyFourHour');
    expect(monthTicks.length).toBeGreaterThan(0);
    expect(monthTicks.length).toBeLessThanOrEqual(8);
  });
});
