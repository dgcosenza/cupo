import {
  clampUnit,
  escapeHtml,
  formatPercent,
  formatResetAbsolute,
  parseDate,
  severityColor,
  severityForUsedFraction,
  usesTwelveHourClock,
} from './format';
import { hexToRgb, mixHex } from './theme';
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
  const safeSize = Number.isFinite(size) && size > 0 ? size : 16;
  const safeLineWidth =
    Number.isFinite(lineWidth) && lineWidth > 0 ? Math.min(lineWidth, safeSize / 2) : 2;
  const arcFraction = hasReading ? clampUnit(fraction) : 0;
  const center = safeSize / 2;
  const radius = Math.max(1, (safeSize - safeLineWidth) / 2);
  const circumference = 2 * Math.PI * radius;
  const dashOffset = circumference * (1 - arcFraction);
  return {
    size: safeSize,
    lineWidth: safeLineWidth,
    center,
    radius,
    circumference,
    dashOffset,
    arcFraction,
  };
}

export function renderUsageRingSvg(opts: {
  fraction: number;
  usedFraction?: number;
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
    usedFraction,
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
  const severitySource = usedFraction != null ? usedFraction : fraction;
  const stroke =
    gaugeColor ??
    (isDisabled
      ? 'var(--text-secondary)'
      : useSeverityColor && !isUnknown
        ? severityColor(severityForUsedFraction(severitySource))
        : 'var(--text-secondary)');

  const opacityAttr = isDisabled ? ' style="opacity:0.4"' : '';
  const showArc = geom.arcFraction > 0.001;

  return `<svg class="usage-ring-svg" width="${geom.size}" height="${geom.size}" viewBox="0 0 ${geom.size} ${geom.size}"${opacityAttr} aria-hidden="true">
    <circle
      class="usage-ring-track"
      cx="${geom.center}"
      cy="${geom.center}"
      r="${geom.radius.toFixed(2)}"
      fill="none"
      stroke="${track}"
      stroke-width="${geom.lineWidth}"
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
      stroke-width="${geom.lineWidth}"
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
  const safeHeight = Number.isFinite(height) && height > 0 ? height : 6;
  const pct = isUnknown ? 0 : Math.round(clampUnit(fraction) * 1000) / 10;
  const trackStyle = trackColor ? `background:${trackColor};` : '';
  const fillColor = gaugeColor ?? 'var(--sev-normal)';
  const opacity = isDisabled ? 'opacity:0.4;' : '';

  return `<div class="usage-bar" style="height:${safeHeight}px;${trackStyle}${opacity}" aria-hidden="true">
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

  const readingsByTs = new Map<number, ChartPoint>();
  for (const pt of history) {
    if (pt.windowId !== window.id) continue;
    if (!Number.isFinite(pt.usedFraction)) continue;
    const ts = parseDate(pt.timestamp)?.getTime();
    const pr = parseDate(pt.resetsAt)?.getTime();
    if (ts == null || pr == null) continue;
    if (ts > readingMs) continue;
    if (Math.abs(pr - resetsAt.getTime()) > toleranceMs) continue;
    if (periodStartMs != null && ts < periodStartMs) continue;
    readingsByTs.set(ts, { dateMs: ts, usedFraction: clampUnit(pt.usedFraction) });
  }

  const inPeriod = periodStartMs == null || readingMs >= periodStartMs;
  if (inPeriod) {
    readingsByTs.set(readingMs, { dateMs: readingMs, usedFraction: clampUnit(window.usedFraction) });
  }

  const readings = Array.from(readingsByTs.values()).sort((a, b) => a.dateMs - b.dateMs);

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

/** Ensure dark brand tints remain legible on dark / Omarchy card backgrounds. */
export function resolveChartStrokeColor(tintHex: string): string {
  const rgb = hexToRgb(tintHex);
  if (!rgb) return '#0A84FF';
  const lin = (c: number) => {
    const v = c / 255;
    return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
  };
  const lum = 0.2126 * lin(rgb.r) + 0.7152 * lin(rgb.g) + 0.0722 * lin(rgb.b);
  if (lum < 0.05) {
    return mixHex(tintHex, '#FFFFFF', 0.42);
  }
  return tintHex;
}

/** Monotone cubic interpolation SVG path builder (Fritsch–Carlson with strict overshoot clamping) */
export function buildMonotonePath(coords: Array<{ x: number; y: number }>): string {
  const clean = coords.filter((p) => Number.isFinite(p.x) && Number.isFinite(p.y));
  if (clean.length === 0) return '';
  if (clean.length === 1) return `M ${clean[0].x.toFixed(2)} ${clean[0].y.toFixed(2)}`;

  // Downsample gently if > 64 points for ultra-crisp lightweight SVG
  let pts = clean;
  if (clean.length > 64) {
    const step = (clean.length - 1) / 60;
    pts = [];
    for (let i = 0; i < 60; i++) {
      pts.push(clean[Math.round(i * step)]);
    }
    pts.push(clean[clean.length - 1]);
  }

  const n = pts.length;
  const dx: number[] = [];
  const dy: number[] = [];
  const slope: number[] = [];
  for (let i = 0; i < n - 1; i++) {
    dx[i] = pts[i + 1].x - pts[i].x;
    dy[i] = pts[i + 1].y - pts[i].y;
    slope[i] = Math.abs(dx[i]) > 1e-9 ? dy[i] / dx[i] : 0;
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

  // Fritsch–Carlson monotonicity circle clamp (alpha^2 + beta^2 <= 9)
  for (let i = 0; i < n - 1; i++) {
    const s = slope[i];
    if (Math.abs(s) < 1e-9) {
      tangent[i] = 0;
      tangent[i + 1] = 0;
      continue;
    }
    const alpha = tangent[i] / s;
    const beta = tangent[i + 1] / s;
    const h = Math.hypot(alpha, beta);
    if (h > 3) {
      const tau = 3 / h;
      tangent[i] = tau * alpha * s;
      tangent[i + 1] = tau * beta * s;
    }
  }

  let d = `M ${pts[0].x.toFixed(2)} ${pts[0].y.toFixed(2)}`;
  for (let i = 0; i < n - 1; i++) {
    const seg = dx[i] / 3;
    const minY = Math.min(pts[i].y, pts[i + 1].y);
    const maxY = Math.max(pts[i].y, pts[i + 1].y);
    const cp1x = pts[i].x + seg;
    const cp1y = Math.min(maxY, Math.max(minY, pts[i].y + tangent[i] * seg));
    const cp2x = pts[i + 1].x - seg;
    const cp2y = Math.min(maxY, Math.max(minY, pts[i + 1].y - tangent[i + 1] * seg));
    d += ` C ${cp1x.toFixed(2)} ${cp1y.toFixed(2)}, ${cp2x.toFixed(2)} ${cp2y.toFixed(2)}, ${pts[i + 1].x.toFixed(2)} ${pts[i + 1].y.toFixed(2)}`;
  }
  return d;
}

export interface ChartHoverSample {
  xPct: number;
  yPct: number;
  used: string;
  left: string;
  time: string;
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
  const height = 120;
  const padTop = 6;
  const padBottom = 6;
  const plotH = height - padTop - padBottom;
  const spanMs = series.endMs - series.startMs;
  if (!Number.isFinite(spanMs) || spanMs <= 0) {
    return `<div class="history-chart-empty">History builds up as Cupo keeps refreshing.</div>`;
  }

  const strokeColor = resolveChartStrokeColor(tintHex);
  const mapX = (ms: number) => clampUnit((ms - series.startMs) / spanMs) * width;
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

  const yTicks = [1, 0.5, 0];

  // Downsample hover metadata to at most 48 points for snappy cursor tracking
  const hoverRaw = series.points;
  const hoverSamples: ChartHoverSample[] = [];
  const hoverCount = Math.min(hoverRaw.length, 48);
  for (let i = 0; i < hoverCount; i++) {
    const idx =
      hoverCount === hoverRaw.length
        ? i
        : i === hoverCount - 1
          ? hoverRaw.length - 1
          : Math.round((i * (hoverRaw.length - 1)) / (hoverCount - 1));
    const pt = hoverRaw[idx];
    const xPct = Math.round(clampUnit((pt.dateMs - series.startMs) / spanMs) * 1000) / 10;
    const yPct = Math.round((mapY(pt.usedFraction) / height) * 1000) / 10;
    hoverSamples.push({
      xPct,
      yPct,
      used: formatPercent(pt.usedFraction),
      left: formatPercent(1 - pt.usedFraction),
      time: formatResetAbsolute(new Date(pt.dateMs), now, clockFormat),
    });
  }
  const encodedHover = escapeHtml(JSON.stringify(hoverSamples));

  return `<div class="history-chart-wrap" role="img" aria-label="${escapeHtml(ariaSummary)}">
    <div class="history-chart-layout">
      <div class="history-chart-y-axis tabular-nums" aria-hidden="true">
        ${yTicks.map((v) => `<span class="chart-y-label">${formatPercent(v)}</span>`).join('')}
      </div>
      <div class="history-chart-plot" data-chart-samples="${encodedHover}">
        <svg class="history-chart-svg" viewBox="0 0 ${width} ${height}" preserveAspectRatio="none">
          <defs>
            <linearGradient id="${gradId}" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stop-color="${strokeColor}" stop-opacity="0.36" />
              <stop offset="100%" stop-color="${strokeColor}" stop-opacity="0.02" />
            </linearGradient>
          </defs>
          ${yTicks
            .map((v) => {
              const y = mapY(v).toFixed(2);
              return `<line x1="0" y1="${y}" x2="${width}" y2="${y}" class="chart-grid-line" vector-effect="non-scaling-stroke" />`;
            })
            .join('')}
          ${ticks
            .map((t) => {
              const x = mapX(t.ms).toFixed(2);
              return `<line x1="${x}" y1="${padTop}" x2="${x}" y2="${baseY.toFixed(2)}" class="chart-grid-line" vector-effect="non-scaling-stroke" />`;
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
            vector-effect="non-scaling-stroke"
          />`
              : ''
          }
          <line x1="${nowX.toFixed(2)}" y1="${padTop}" x2="${nowX.toFixed(2)}" y2="${baseY.toFixed(2)}" class="chart-now-rule" vector-effect="non-scaling-stroke" />
          ${areaPath ? `<path d="${areaPath}" fill="url(#${gradId})" />` : ''}
          ${linePath ? `<path d="${linePath}" fill="none" stroke="${strokeColor}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" vector-effect="non-scaling-stroke" />` : ''}
        </svg>
        <div class="chart-hover-crosshair hidden" aria-hidden="true"></div>
        <div class="chart-hover-dot hidden" style="background:${strokeColor};" aria-hidden="true"></div>
        <div class="history-chart-tooltip hidden tabular-nums" role="tooltip"></div>
      </div>
      <div class="history-chart-x-axis tabular-nums" aria-hidden="true">
        ${ticks
          .map((t) => {
            const pct = clampUnit((t.ms - series.startMs) / spanMs) * 100;
            const alignClass =
              pct < 7 ? ' is-start' : pct > 93 ? ' is-end' : '';
            return `<span class="chart-x-label${alignClass}" style="left:${pct.toFixed(2)}%">${escapeHtml(t.label)}</span>`;
          })
          .join('')}
      </div>
    </div>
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
