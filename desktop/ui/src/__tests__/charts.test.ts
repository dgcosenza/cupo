import { describe, expect, it } from 'vitest';
import {
  buildChartTicks,
  buildHistoryChartSeries,
  buildMonotonePath,
  computeRingGeometry,
  renderHistoryChartHtml,
  renderUsageBarHtml,
  renderUsageRingSvg,
  resolveChartStrokeColor,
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

  it('guards against NaN/Infinity/negative inputs and clamps Fritsch-Carlson curves without overshoot', () => {
    const safeRing = renderUsageRingSvg({
      fraction: Number.NaN,
      size: -10,
      lineWidth: Number.POSITIVE_INFINITY,
    });
    expect(safeRing).not.toContain('NaN');
    expect(safeRing).not.toContain('Infinity');

    const safeBar = renderUsageBarHtml({ fraction: Number.POSITIVE_INFINITY, height: -4 });
    expect(safeBar).not.toContain('NaN');
    expect(safeBar).toContain('height:6px');

    // Steep step function (y=114 -> y=6 -> y=6): all cubic control-point Y values must stay in [6, 114]
    const path = buildMonotonePath([
      { x: 0, y: 114 },
      { x: 10, y: 114 },
      { x: 20, y: 6 },
      { x: 100, y: 6 },
      { x: Number.NaN, y: 50 },
    ]);
    expect(path).not.toContain('NaN');
    const cubicMatches = [...path.matchAll(/C\s+([\d.-]+)\s+([\d.-]+),\s+([\d.-]+)\s+([\d.-]+),\s+([\d.-]+)\s+([\d.-]+)/g)];
    expect(cubicMatches.length).toBeGreaterThan(0);
    for (const m of cubicMatches) {
      const cp1y = Number(m[2]);
      const cp2y = Number(m[4]);
      expect(cp1y).toBeGreaterThanOrEqual(6);
      expect(cp1y).toBeLessThanOrEqual(114);
      expect(cp2y).toBeGreaterThanOrEqual(6);
      expect(cp2y).toBeLessThanOrEqual(114);
    }
  });

  it('keeps axis labels out of stretched SVG, lifts ultra-dark tints, and embeds hover tooltip data', () => {
    expect(resolveChartStrokeColor('#D97757')).toBe('#D97757');
    expect(resolveChartStrokeColor('#111111')).not.toBe('#111111');
    expect(resolveChartStrokeColor('#0F172A')).not.toBe('#0F172A');

    const history: HistoryPoint[] = [
      { windowId: 'five_hour', timestamp: '2026-12-22T09:30:00Z', usedFraction: 0.1, resetsAt },
      { windowId: 'five_hour', timestamp: '2026-12-22T10:30:00Z', usedFraction: Number.NaN, resetsAt },
      { windowId: 'five_hour', timestamp: '2026-12-22T11:30:00Z', usedFraction: 0.35, resetsAt },
    ];
    const html = renderHistoryChartHtml({
      window: win,
      history,
      now,
      tintHex: '#111111',
      clockFormat: 'twelveHour',
    });
    expect(html).not.toContain('NaN');
    expect(html).not.toContain('<text');
    expect(html).toContain('history-chart-y-axis');
    expect(html).toContain('history-chart-x-axis');
    expect(html).toContain('data-chart-samples=');
    expect(html).toContain('history-chart-tooltip');
  });
});
