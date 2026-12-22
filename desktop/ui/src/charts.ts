import {
  clampUnit,
  escapeHtml,
  formatPercent,
  parseDate,
  severityColor,
  severityForUsedFraction,
  usesTwelveHourClock,
} from './format';
import type { ClockFormat, HistoryPoint, QuotaWindow } from './types';

export interface RingGeometry {
  size: number;
  lineWidth: number;
  center: number;
  radius: number;
  circumference: number;
  dashOffset: number;
  arcFraction: number;
}

export function computeRingGeometry(
  size: number,
  lineWidth: number,
  fraction: number,
  hasReading = true
): RingGeometry {
  const arcFraction = hasReading ? clampUnit(fraction) : 0;
  const center = size / 2;
  const radius = Math.max(1, (size - lineWidth) / 2);
  const circumference = 2 * Math.PI * radius;
  const dashOffset = circumference * (1 - arcFraction);
  return {
    size,
    lineWidth,
    center,
    radius,
    circumference,
    dashOffset,
    arcFraction,
  };
}

export function renderUsageRingSvg(opts: {
  fraction: number;
  size: number;
  lineWidth: number;
  isDisabled?: boolean;
  isUnknown?: boolean;
  gaugeColor?: string | null;
  trackColor?: string | null;
  useSeverityColor?: boolean;
}): string {
  const {
    fraction,
    size,
    lineWidth,
    isDisabled = false,
    isUnknown = false,
    gaugeColor = null,
    trackColor = null,
    useSeverityColor = false,
  } = opts;

  const geom = computeRingGeometry(size, lineWidth, fraction, !isUnknown);
  const track = trackColor ?? 'var(--ring-track)';
  const stroke =
    gaugeColor ??
    (isDisabled
      ? 'var(--text-secondary)'
      : useSeverityColor && !isUnknown
        ? severityColor(severityForUsedFraction(fraction))
        : 'var(--text-secondary)');

  const opacityAttr = isDisabled ? ' style="opacity:0.4"' : '';
  const showArc = geom.arcFraction > 0.001;

  return `<svg class="usage-ring-svg" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}"${opacityAttr} aria-hidden="true">
    <circle
      class="usage-ring-track"
      cx="${geom.center}"
      cy="${geom.center}"
      r="${geom.radius.toFixed(2)}"
      fill="none"
      stroke="${track}"
      stroke-width="${lineWidth}"
    />
    ${
      showArc
        ? `<circle
      class="usage-ring-arc"
      cx="${geom.center}"
      cy="${geom.center}"
      r="${geom.radius.toFixed(2)}"
      fill="none"
      stroke="${stroke}"
      stroke-width="${lineWidth}"
      stroke-linecap="round"
      stroke-dasharray="${geom.circumference.toFixed(2)}"
      stroke-dashoffset="${geom.dashOffset.toFixed(2)}"
      transform="rotate(-90 ${geom.center} ${geom.center})"
    />`
        : ''
    }
  </svg>`;
}

export function renderUsageBarHtml(opts: {
  fraction: number;
  height?: number;
  isDisabled?: boolean;
  isUnknown?: boolean;
  gaugeColor?: string | null;
  trackColor?: string | null;
}): string {
  const {
    fraction,
    height = 6,
    isDisabled = false,
    isUnknown = false,
    gaugeColor = null,
    trackColor = null,
  } = opts;
  const pct = isUnknown ? 0 : Math.round(clampUnit(fraction) * 1000) / 10;
  const trackStyle = trackColor ? `background:${trackColor};` : '';
  const fillColor = gaugeColor ?? 'var(--sev-normal)';
  const opacity = isDisabled ? 'opacity:0.4;' : '';

  return `<div class="usage-bar" style="height:${height}px;${trackStyle}${opacity}" aria-hidden="true">
    ${pct > 0 ? `<div class="usage-bar-fill" style="width:${pct}%;background:${fillColor};"></div>` : ''}
  </div>`;
}

export function renderElapsedBarHtml(fraction: number): string {
  const pct = Math.round(clampUnit(fraction) * 100);
  return `<div class="elapsed-bar-wrap">
    <div class="elapsed-bar" aria-hidden="true">
      <div class="elapsed-bar-fill" style="width:${pct}%;"></div>
    </div>
    <div class="elapsed-bar-caption">${pct}% of the window has elapsed</div>
  </div>`;
}

export interface ChartPoint {
  dateMs: number;
  usedFraction: number;
}

export interface HistoryChartSeries {
  points: ChartPoint[];
  pace: [ChartPoint, ChartPoint] | null;
  startMs: number;
  endMs: number;
  nowMs: number;
}

/** Exact port of HistoryChartSeries.make */
export function buildHistoryChartSeries(
  window: QuotaWindow,
  history: HistoryPoint[],
  now: Date,
  readingAt?: Date | null
): HistoryChartSeries | null {
  if (window.isDisabled) return null;
  const resetsAt = parseDate(window.resetsAt);
  if (!resetsAt || resetsAt.getTime() <= now.getTime()) return null;

  const periodStartMs =
    window.duration && Number.isFinite(window.duration) && window.duration > 0
      ? resetsAt.getTime() - window.duration * 1000
      : null;

  if (periodStartMs != null && periodStartMs > now.getTime()) return null;

  const nowMs = now.getTime();
  const readingMs = Math.min(readingAt ? readingAt.getTime() : nowMs, nowMs);
  const toleranceMs = 120_000;

  const readings: ChartPoint[] = [];
  for (const pt of history) {
    if (pt.windowId !== window.id) continue;
    const ts = parseDate(pt.timestamp)?.getTime();
    const pr = parseDate(pt.resetsAt)?.getTime();
    if (ts == null || pr == null) continue;
    if (ts > nowMs) continue;
    if (Math.abs(pr - resetsAt.getTime()) > toleranceMs) continue;
    if (periodStartMs != null && ts < periodStartMs) continue;
    readings.push({ dateMs: ts, usedFraction: clampUnit(pt.usedFraction) });
  }

  readings.sort((a, b) => a.dateMs - b.dateMs);

  const inPeriod = periodStartMs == null || readingMs >= periodStartMs;
  const last = readings[readings.length - 1];
  const isRepeat =
    last != null &&
    last.dateMs === readingMs &&
    Math.abs(last.usedFraction - clampUnit(window.usedFraction)) < 1e-6;

  if (inPeriod && !isRepeat) {
    readings.push({ dateMs: readingMs, usedFraction: clampUnit(window.usedFraction) });
    readings.sort((a, b) => a.dateMs - b.dateMs);
  }

  if (readings.length < 2) return null;

  const startMs = periodStartMs ?? readings[0].dateMs;
  const endMs = resetsAt.getTime();
  if (startMs >= endMs) return null;

  const pace: [ChartPoint, ChartPoint] | null =
    periodStartMs != null
      ? [
          { dateMs: startMs, usedFraction: 0 },
          { dateMs: endMs, usedFraction: 1 },
        ]
      : null;

  return { points: readings, pace, startMs, endMs, nowMs };
}

export interface ChartTick {
  ms: number;
  label: string;
}

const SHORT_WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const SHORT_MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function formatHourTick(d: Date, clockFormat: ClockFormat): string {
  const h = d.getHours();
  if (usesTwelveHourClock(clockFormat)) {
    const period = h >= 12 ? 'PM' : 'AM';
    const h12 = h % 12 === 0 ? 12 : h % 12;
    return `${h12} ${period}`;
  }
  return h < 10 ? `0${h}` : String(h);
}

/** Exact port of HistoryChartAxis.make */
export function buildChartTicks(
  startMs: number,
  endMs: number,
  clockFormat: ClockFormat
): ChartTick[] {
  if (endMs <= startMs) return [];
  const spanSec = (endMs - startMs) / 1000;
  const DAY = 86_400;
  const MAX_TICKS = 8;

  if (spanSec <= 2 * DAY) {
    const hourSteps = [1, 2, 3, 4, 6, 8, 12];
    for (const step of hourSteps) {
      const ticks: ChartTick[] = [];
      const cursor = new Date(startMs);
      cursor.setMinutes(0, 0, 0);
      cursor.setHours(cursor.getHours() + 1);
      let ok = true;
      while (cursor.getTime() <= endMs) {
        if (cursor.getHours() % step === 0) {
          if (ticks.length >= MAX_TICKS) {
            ok = false;
            break;
          }
          ticks.push({ ms: cursor.getTime(), label: formatHourTick(cursor, clockFormat) });
        }
        cursor.setHours(cursor.getHours() + 1);
      }
      if (ok) return ticks;
    }
    return [];
  }

  const isWeekday = spanSec <= 8 * DAY;
  const daySteps = isWeekday ? [1, 2] : [1, 2, 3, 7, 14, 28, 30];
  for (const step of daySteps) {
    const ticks: ChartTick[] = [];
    const cursor = new Date(startMs);
    cursor.setHours(0, 0, 0, 0);
    if (cursor.getTime() < startMs) {
      cursor.setDate(cursor.getDate() + 1);
    }
    let ok = true;
    while (cursor.getTime() <= endMs) {
      if (ticks.length >= MAX_TICKS) {
        ok = false;
        break;
      }
      const label = isWeekday
        ? SHORT_WEEKDAYS[cursor.getDay()]
        : `${cursor.getDate()} ${SHORT_MONTHS[cursor.getMonth()]}`;
      ticks.push({ ms: cursor.getTime(), label });
      cursor.setDate(cursor.getDate() + step);
    }
    if (ok) return ticks;
  }
  return [];
}

/** Monotone cubic interpolation SVG path builder (Fritsch–Carlson) */
export function buildMonotonePath(coords: Array<{ x: number; y: number }>): string {
  if (coords.length === 0) return '';
  if (coords.length === 1) return `M ${coords[0].x.toFixed(2)} ${coords[0].y.toFixed(2)}`;

  // Downsample gently if > 60 points for ultra-crisp lightweight SVG
  let pts = coords;
  if (coords.length > 64) {
    const step = (coords.length - 1) / 60;
    pts = [];
    for (let i = 0; i < 60; i++) {
      pts.push(coords[Math.round(i * step)]);
    }
    pts.push(coords[coords.length - 1]);
  }

  const n = pts.length;
  const dx: number[] = [];
  const dy: number[] = [];
  const slope: number[] = [];
  for (let i = 0; i < n - 1; i++) {
    dx[i] = pts[i + 1].x - pts[i].x;
    dy[i] = pts[i + 1].y - pts[i].y;
    slope[i] = dx[i] !== 0 ? dy[i] / dx[i] : 0;
  }

  const tangent: number[] = new Array(n).fill(0);
  tangent[0] = slope[0];
  tangent[n - 1] = slope[n - 2];
  for (let i = 1; i < n - 1; i++) {
    if (slope[i - 1] * slope[i] <= 0) {
      tangent[i] = 0;
    } else {
      tangent[i] = (slope[i - 1] + slope[i]) / 2;
    }
  }

  let d = `M ${pts[0].x.toFixed(2)} ${pts[0].y.toFixed(2)}`;
  for (let i = 0; i < n - 1; i++) {
    const seg = dx[i] / 3;
    const cp1x = pts[i].x + seg;
    const cp1y = pts[i].y + tangent[i] * seg;
    const cp2x = pts[i + 1].x - seg;
    const cp2y = pts[i + 1].y - tangent[i + 1] * seg;
    d += ` C ${cp1x.toFixed(2)} ${cp1y.toFixed(2)}, ${cp2x.toFixed(2)} ${cp2y.toFixed(2)}, ${pts[i + 1].x.toFixed(2)} ${pts[i + 1].y.toFixed(2)}`;
  }
  return d;
}

let chartGradUid = 0;

export function renderHistoryChartHtml(opts: {
  window: QuotaWindow;
  history: HistoryPoint[];
  now: Date;
  readingAt?: Date | null;
  tintHex: string;
  clockFormat: ClockFormat;
}): string {
  const { window, history, now, readingAt, tintHex, clockFormat } = opts;
  const series = buildHistoryChartSeries(window, history, now, readingAt);
  if (!series) {
    return `<div class="history-chart-empty">History builds up as Cupo keeps refreshing.</div>`;
  }

  const width = 360;
  const height = 152;
  const padLeft = 36;
  const padRight = 14;
  const padTop = 10;
  const padBottom = 22;
  const plotW = width - padLeft - padRight;
  const plotH = height - padTop - padBottom;
  const spanMs = series.endMs - series.startMs;

  const mapX = (ms: number) => padLeft + clampUnit((ms - series.startMs) / spanMs) * plotW;
  const mapY = (frac: number) => padTop + (1 - clampUnit(frac)) * plotH;

  const coords = series.points.map((p) => ({ x: mapX(p.dateMs), y: mapY(p.usedFraction) }));
  const linePath = buildMonotonePath(coords);
  const baseY = mapY(0);
  const areaPath =
    coords.length >= 2
      ? `${linePath} L ${coords[coords.length - 1].x.toFixed(2)} ${baseY.toFixed(2)} L ${coords[0].x.toFixed(2)} ${baseY.toFixed(2)} Z`
      : '';

  const ticks = buildChartTicks(series.startMs, series.endMs, clockFormat);
  const nowX = mapX(series.nowMs);
  chartGradUid += 1;
  const gradId = `cupo-chart-grad-${chartGradUid}`;

  const usedNowText = formatPercent(series.points[series.points.length - 1]?.usedFraction ?? 0);
  const paceNowPct = formatPercent(clampUnit((series.nowMs - series.startMs) / spanMs));
  const ariaSummary = series.pace
    ? `Usage history: Used ${usedNowText} now; even pace would be ${paceNowPct}`
    : `Usage history: Used ${usedNowText} now`;

  const yTicks = [0, 0.5, 1];

  return `<div class="history-chart-wrap" role="img" aria-label="${escapeHtml(ariaSummary)}">
    <svg class="history-chart-svg" viewBox="0 0 ${width} ${height}" preserveAspectRatio="none">
      <defs>
        <linearGradient id="${gradId}" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stop-color="${tintHex}" stop-opacity="0.38" />
          <stop offset="100%" stop-color="${tintHex}" stop-opacity="0.02" />
        </linearGradient>
      </defs>
      ${yTicks
        .map((v) => {
          const y = mapY(v).toFixed(2);
          return `<line x1="${padLeft}" y1="${y}" x2="${width - padRight}" y2="${y}" class="chart-grid-line" />
          <text x="${padLeft - 6}" y="${(mapY(v) + 3.5).toFixed(2)}" text-anchor="end" class="chart-axis-label">${formatPercent(v)}</text>`;
        })
        .join('')}
      ${ticks
        .map((t) => {
          const x = mapX(t.ms).toFixed(2);
          return `<line x1="${x}" y1="${padTop}" x2="${x}" y2="${baseY.toFixed(2)}" class="chart-grid-line" />
          <text x="${x}" y="${height - 5}" text-anchor="middle" class="chart-axis-label">${escapeHtml(t.label)}</text>`;
        })
        .join('')}
      ${
        series.pace
          ? `<line
        x1="${mapX(series.pace[0].dateMs).toFixed(2)}"
        y1="${mapY(0).toFixed(2)}"
        x2="${mapX(series.pace[1].dateMs).toFixed(2)}"
        y2="${mapY(1).toFixed(2)}"
        class="chart-pace-line"
      />`
          : ''
      }
      <line x1="${nowX.toFixed(2)}" y1="${padTop}" x2="${nowX.toFixed(2)}" y2="${baseY.toFixed(2)}" class="chart-now-rule" />
      ${areaPath ? `<path d="${areaPath}" fill="url(#${gradId})" />` : ''}
      ${linePath ? `<path d="${linePath}" fill="none" stroke="${tintHex}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" />` : ''}
    </svg>
    ${
      series.pace
        ? `<div class="chart-pace-legend">
      <span class="chart-pace-swatch" aria-hidden="true"></span>
      <span>Even pace to reset</span>
    </div>`
        : ''
    }
  </div>`;
}
