import { getAccountIdentity, getAgentTemplate, getProviderDescriptor } from './catalog';
import { escapeHtml } from './format';
import { iconGlyphUsesWhite, mixHex } from './theme';
import type { AgentAccount, ProviderKind } from './types';

/** Exact official xAI Grok mark paths from Sources/CupoUI/Components/AgentMarkShape.swift (bounds 56..456) */
export const XAI_GROK_PATHS = [
  'M210.484 312.759L343.465 210.383C349.984 205.364 359.302 207.322 362.408 215.117C378.758 256.231 371.454 305.64 338.925 339.563C306.397 373.487 261.137 380.927 219.768 363.983L174.577 385.803C239.394 432.008 318.104 420.581 367.289 369.251C406.303 328.564 418.386 273.104 407.088 223.091L407.19 223.198C390.807 149.726 411.218 120.359 453.03 60.3072C454.02 58.8833 455.01 57.4595 456 56L400.978 113.382V113.204L210.45 312.794',
  'M183.042 337.641C136.519 291.294 144.54 219.567 184.236 178.203C213.59 147.59 261.683 135.096 303.666 153.464L348.755 131.75C340.632 125.627 330.221 119.042 318.275 114.414C264.277 91.2407 199.63 102.774 155.735 148.516C113.513 192.549 100.236 260.254 123.036 318.027C140.069 361.206 112.148 391.748 84.0229 422.575C74.0561 433.503 64.0553 444.431 56 456L183.007 337.677',
] as const;

/** Exact Meta Muse Code mark paths matching Sources/CupoUI/Components/AgentMarkShape.swift (viewBox 0..100) */
export const META_MUSE_PATHS = [
  'M50 8C51.4 16 54 19.6 61 21C54 22.4 51.4 26 50 34C48.6 26 46 22.4 39 21C46 19.6 48.6 16 50 8Z',
  'M50 50C57 41 64 38 73 38C85.5 38 94 48.5 94 62C94 75.5 85.5 86 73 86C63 86 56.5 81 50 72C43.5 81 37 86 27 86C14.5 86 6 75.5 6 62C6 48.5 14.5 38 27 38C36 38 43 41 50 50ZM41 62C36.5 54 32.5 49 27 49C20.5 49 17 54.8 17 62C17 69.2 20.5 75 27 75C32.5 75 36.5 70 41 62ZM59 62C63.5 70 67.5 75 73 75C79.5 75 83 69.2 83 62C83 54.8 79.5 49 73 49C67.5 49 63.5 54 59 62Z',
] as const;

let iconUidCounter = 0;
function nextUid(prefix: string): string {
  iconUidCounter += 1;
  return `${prefix}-${iconUidCounter}`;
}

/** Crisp 24x24 SF-Symbol-equivalent paths for all 24 curated symbols & provider fallbacks */
export function renderSymbolGlyphSvg(symbolName: string, color = 'currentColor', size = 18): string {
  const s = `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="${color}" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">`;
  const f = `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="${color}" aria-hidden="true">`;

  switch (symbolName) {
    case 'sparkles':
    case 'sparkle':
      return `${f}<path d="M12 2l2.1 6.4L20.5 10.5l-6.4 2.1L12 19l-2.1-6.4-6.4-2.1 6.4-2.1L12 2zm7.5 13.5l1 2.5 2.5 1-2.5 1-1 2.5-1-2.5-2.5-1 2.5-1 1-2.5z"/></svg>`;
    case 'brain':
      return `${s}<path d="M9.5 4.5a3 3 0 0 0-3 3c0 .4.1.8.2 1.1A3.2 3.2 0 0 0 4 11.7c0 1.4.9 2.6 2.2 3a3 3 0 0 0 2.8 4.3h1V4.5h-.5zm5 0a3 3 0 0 1 3 3c0 .4-.1.8-.2 1.1A3.2 3.2 0 0 1 20 11.7c0 1.4-.9 2.6-2.2 3a3 3 0 0 1-2.8 4.3h-1V4.5h.5z"/><path d="M12 4.5V19"/></svg>`;
    case 'wand.and.stars':
      return `${s}<path d="M15 4V2m0 14v-2M8 9h2m10 0h2m-4.2-4.2L19 3.5M10.8 13.2L3 21l-1-1 7.8-7.8 1 1zm7-2.4l1.3 1.3M10.8 4.8L9.5 3.5"/></svg>`;
    case 'bolt.fill':
      return `${f}<path d="M13.3 2L4 13.2h6.8L9.8 22 20 10.5h-6.9L13.3 2z"/></svg>`;
    case 'cpu':
    case 'cpu.fill':
      return `${s}<rect x="6" y="6" width="12" height="12" rx="2"/><rect x="9.5" y="9.5" width="5" height="5" fill="${color}" stroke="none"/><path d="M9 2v4m6-4v4M9 18v4m6-4v4M2 9h4m-4 6h4m12-6h4m-4 6h4"/></svg>`;
    case 'terminal':
    case 'terminal.fill':
      return `${s}<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M7.5 9.5l3 2.5-3 2.5M12.5 14.5h4"/></svg>`;
    case 'chevron.left.forwardslash.chevron.right':
      return `${s}<path d="M8 7l-5 5 5 5M16 7l5 5-5 5M13.5 5l-3 14"/></svg>`;
    case 'curlybraces':
      return `${s}<path d="M8.5 4.5C6.8 4.5 6 5.4 6 7v2.6c0 1.1-.6 2-1.8 2.4 1.2.4 1.8 1.3 1.8 2.4V17c0 1.6.8 2.5 2.5 2.5M15.5 4.5c1.7 0 2.5.9 2.5 2.5v2.6c0 1.1.6 2 1.8 2.4-1.2.4-1.8 1.3-1.8 2.4V17c0 1.6-.8 2.5-2.5 2.5"/></svg>`;
    case 'hammer.fill':
      return `${s}<path d="M14.5 5.5l4 4-2.5 2.5-4-4 2.5-2.5zM12 8L4.5 15.5a1.8 1.8 0 0 0 2.5 2.5L14.5 10.5M11.5 5l1.5-1.5a2 2 0 0 1 2.8 0l2.2 2.2"/></svg>`;
    case 'wrench.and.screwdriver.fill':
      return `${s}<path d="M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3-3a5 5 0 0 1-6.9 6.9l-6.6 6.6a2 2 0 1 1-2.8-2.8l6.6-6.6a5 5 0 0 1 6.9-6.9l-3.2 2.8z"/></svg>`;
    case 'gearshape.fill':
    case 'gearshape.2':
      return `${s}<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9c0 .7.4 1.3 1 1.5h.1a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/></svg>`;
    case 'puzzlepiece.fill':
      return `${s}<path d="M19.4 12.6A2.2 2.2 0 0 0 17 10V7a1 1 0 0 0-1-1h-3a2.2 2.2 0 1 1-4 0H6a1 1 0 0 0-1 1v3a2.2 2.2 0 1 1 0 4v3a1 1 0 0 0 1 1h3a2.2 2.2 0 1 0 4 0h3a1 1 0 0 0 1-1v-3a2.2 2.2 0 0 0 2.4-1.4z"/></svg>`;
    case 'cube':
    case 'cube.fill':
      return `${s}<path d="M12 2.8L4 7.3v9.4l8 4.5 8-4.5V7.3l-8-4.5zM12 12v9.2M12 12L4 7.3M12 12l8-4.7"/></svg>`;
    case 'shippingbox.fill':
      return `${s}<path d="M21 8l-9-5-9 5v8l9 5 9-5V8zM3.3 8.2L12 13l8.7-4.8M12 13v9M7.5 5.5l9 5"/></svg>`;
    case 'server.rack':
      return `${s}<rect x="3" y="4" width="18" height="6" rx="1.5"/><rect x="3" y="14" width="18" height="6" rx="1.5"/><circle cx="7" cy="7" r="1" fill="${color}" stroke="none"/><circle cx="7" cy="17" r="1" fill="${color}" stroke="none"/></svg>`;
    case 'network':
      return `${s}<circle cx="12" cy="12" r="9"/><path d="M3.6 9h16.8M3.6 15h16.8M12 3a13.5 13.5 0 0 0 0 18M12 3a13.5 13.5 0 0 1 0 18"/></svg>`;
    case 'bubble.left.and.bubble.right':
    case 'bubble.left.and.bubble.right.fill':
    case 'bubble.left.and.text.bubble.right':
      return `${s}<path d="M16 4H6a3 3 0 0 0-3 3v6a3 3 0 0 0 3 3h1v3l3.5-3H16a3 3 0 0 0 3-3V7a3 3 0 0 0-3-3z"/></svg>`;
    case 'doc.text.fill':
      return `${s}<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8l-5-5z"/><path d="M14 3v5h5M9 13h6M9 17h4"/></svg>`;
    case 'waveform':
      return `${s}<path d="M3 12v0m3-4v8m3-11v14m3-10v6m3-9v12m3-8v4m3-2v0"/></svg>`;
    case 'eye.fill':
      return `${s}<path d="M2 12s3.8-6.5 10-6.5S22 12 22 12s-3.8 6.5-10 6.5S2 12 2 12z"/><circle cx="12" cy="12" r="3"/></svg>`;
    case 'lightbulb.fill':
      return `${s}<path d="M9 18h6M10 21h4M12 3a6 6 0 0 0-3.7 10.7c.7.6 1.2 1.4 1.2 2.3h5c0-.9.5-1.7 1.2-2.3A6 6 0 0 0 12 3z"/></svg>`;
    case 'chart.bar.fill':
      return `${s}<path d="M5 19v-6m7 6V5m7 14v-9M3 19h18"/></svg>`;
    case 'cloud.fill':
      return `${s}<path d="M7.5 18.5h10a4 4 0 0 0 .8-7.9A5.5 5.5 0 0 0 7.7 9 4.2 4.2 0 0 0 7.5 18.5z"/></svg>`;
    case 'paperplane.fill':
      return `${s}<path d="M21 3L10 14M21 3l-6.5 18-4.5-7-7-4.5L21 3z"/></svg>`;
    case 'slider.horizontal.3':
      return `${s}<path d="M4 7h16M4 12h16M4 17h16"/><circle cx="9" cy="7" r="2" fill="${color}" stroke="none"/><circle cx="15" cy="12" r="2" fill="${color}" stroke="none"/><circle cx="10" cy="17" r="2" fill="${color}" stroke="none"/></svg>`;
    case 'key':
      return `${s}<circle cx="8" cy="14" r="4"/><path d="M11 11l8.5-8.5M16 6l2.5 2.5M18.5 3.5L21 6"/></svg>`;
    case 'creditcard':
      return `${s}<rect x="2.5" y="5" width="19" height="14" rx="2.5"/><path d="M2.5 10h19M6.5 15h4"/></svg>`;
    case 'dollarsign.circle':
      return `${s}<circle cx="12" cy="12" r="9"/><path d="M12 7v10m2.5-7.8c0-1.2-1.1-2-2.5-2s-2.5.8-2.5 2c0 2.6 5 1.6 5 4.5 0 1.2-1.1 2-2.5 2s-2.5-.8-2.5-2"/></svg>`;
    case 'moon':
    case 'moon.stars.fill':
      return `${s}<path d="M19.5 14.5A7.5 7.5 0 1 1 9.5 4.5a6 6 0 0 0 10 10z"/></svg>`;
    case 'drop.fill':
      return `${s}<path d="M12 3.2S6 10.3 6 14.4a6 6 0 1 0 12 0C18 10.3 12 3.2 12 3.2z"/></svg>`;
    case 'mic':
      return `${s}<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v3m-3 0h6"/></svg>`;
    case 'translate':
      return `${s}<path d="M4 6h9M8.5 4v2m-3 0c.5 3.8 2.5 7 5.5 9M11.5 6c-.6 3.5-2.6 6.8-6 9M13.5 20l3.2-9 3.3 9m-5.5-3h4.5"/></svg>`;
    case 'magnifyingglass':
      return `${s}<circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L20.5 20.5"/></svg>`;
    case 'wind':
      return `${s}<path d="M3 9h11.5a2.5 2.5 0 1 0-2.5-2.5M3 13h15a2.5 2.5 0 1 1-2.5 2.5M3 17h7.5a2 2 0 1 1-2 2"/></svg>`;
    case 'triangle':
      return `${f}<path d="M12 4L21 19.5H3L12 4z"/></svg>`;
    case 'link':
      return `${s}<path d="M10 13.5a4.5 4.5 0 0 0 6.4 0l2.4-2.4a4.5 4.5 0 0 0-6.4-6.4L11 6m3 4.5a4.5 4.5 0 0 0-6.4 0l-2.4 2.4a4.5 4.5 0 0 0 6.4 6.4L13 18"/></svg>`;
    case 'gauge':
      return `${s}<path d="M4.5 16.5a8.5 8.5 0 1 1 15 0M12 13l4-4"/><circle cx="12" cy="13" r="1.5" fill="${color}" stroke="none"/></svg>`;
    case 'speaker.wave.2':
      return `${s}<path d="M4 9.5h4l5-4v13l-5-4H4v-5zM16.5 8.5a5 5 0 0 1 0 7M19 6a8.5 8.5 0 0 1 0 12"/></svg>`;
    case 'arrow.triangle.branch':
      return `${s}<circle cx="6" cy="6" r="2.2"/><circle cx="18" cy="6" r="2.2"/><circle cx="6" cy="18" r="2.2"/><path d="M6 8.2v7.6M18 8.2c0 4.5-3 5.5-12 5.5"/></svg>`;
    case 'square.stack.3d.up':
      return `${s}<path d="M12 3L3.5 7.5 12 12l8.5-4.5L12 3zM3.5 12l8.5 4.5 8.5-4.5M3.5 16.5L12 21l8.5-4.5"/></svg>`;
    case 'plus.forwardslash.minus':
      return `${s}<path d="M6 4v6M3 7h6M18 5L6 19M15 17h6"/></svg>`;
    case 'cursorarrow.rays':
      return `${s}<path d="M6 4l5.5 15 2.5-5.5L19.5 11 6 4z"/></svg>`;
    case 'atom':
      return `${s}<circle cx="12" cy="12" r="1.6" fill="${color}" stroke="none"/><ellipse cx="12" cy="12" rx="9" ry="3.8" transform="rotate(30 12 12)"/><ellipse cx="12" cy="12" rx="9" ry="3.8" transform="rotate(-30 12 12)"/></svg>`;
    default:
      return `${f}<circle cx="12" cy="12" r="5"/></svg>`;
  }
}

const SAFE_HEX_COLOR_RE = /^#[0-9a-fA-F]{3}(?:[0-9a-fA-F]{3})?$/;

function sanitizeTintHex(raw?: string | null): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  return SAFE_HEX_COLOR_RE.test(trimmed) ? trimmed : null;
}

function renderGradientTile(size: number, tintHex: string, innerSvg: string): string {
  const safeTint = sanitizeTintHex(tintHex) ?? '#8E8E93';
  const id = nextUid('tile');
  const top = mixHex(safeTint, '#FFFFFF', 0.1);
  const bottom = mixHex(safeTint, '#000000', 0.1);
  const r = (size * 0.225).toFixed(2);
  return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}" aria-hidden="true">
    <defs>
      <linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stop-color="${top}" />
        <stop offset="100%" stop-color="${bottom}" />
      </linearGradient>
    </defs>
    <rect x="0" y="0" width="${size}" height="${size}" rx="${r}" ry="${r}" fill="url(#${id})" />
    ${innerSvg}
  </svg>`;
}

/** Custom crisp brand icons matching macOS Cupo screenshots (overview.png, detail.png, menubar.png, editor.png) */
function renderBrandIcon(
  brandKey: string,
  size: number,
  tintOverride?: string | null
): string | null {
  const safeTintOverride = sanitizeTintHex(tintOverride);
  tintOverride = safeTintOverride;
  switch (brandKey) {
    case 'claudeCode': {
      // Iconic orange-coral Claude sunburst tile
      const tint = tintOverride || '#D97757';
      const id = nextUid('claude');
      const top = mixHex(tint, '#FFFFFF', 0.12);
      const bottom = mixHex(tint, '#000000', 0.08);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <g stroke="${fg}" stroke-width="3.4" stroke-linecap="round">
          <line x1="32" y1="12" x2="32" y2="52"/>
          <line x1="12" y1="32" x2="52" y2="32"/>
          <line x1="17.8" y1="17.8" x2="46.2" y2="46.2"/>
          <line x1="46.2" y1="17.8" x2="17.8" y2="46.2"/>
          <line x1="22" y1="14.7" x2="42" y2="49.3"/>
          <line x1="42" y1="14.7" x2="22" y2="49.3"/>
          <line x1="14.7" y1="22" x2="49.3" y2="42"/>
          <line x1="49.3" y1="22" x2="14.7" y2="42"/>
        </g>
        <circle cx="32" cy="32" r="5" fill="${fg}"/>
      </svg>`;
    }

    case 'codex':
    case 'chatgpt': {
      // Crisp white rounded tile with dark OpenAI hexagonal blossom knot (matching overview.png)
      const bg = tintOverride || '#F7F7F8';
      const fg = tintOverride ? (iconGlyphUsesWhite(tintOverride) ? '#FFFFFF' : '#111111') : '#18181B';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <rect width="64" height="64" rx="14.4" fill="${bg}"/>
        <g fill="none" stroke="${fg}" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round" transform="translate(32 32)">
          <path d="M-2 -18.5a8.8 8.8 0 0 1 13.4 4.3l3.6 6.2a8.8 8.8 0 0 1-3.2 12"/>
          <path d="M15 -9.5a8.8 8.8 0 0 1 2.9 13.7l-3.6 6.2a8.8 8.8 0 0 1-12 3.2"/>
          <path d="M17 9a8.8 8.8 0 0 1-10.5 9.4l-7.2 0a8.8 8.8 0 0 1-8.8-8.8"/>
          <path d="M2 18.5a8.8 8.8 0 0 1-13.4-4.3l-3.6-6.2a8.8 8.8 0 0 1 3.2-12"/>
          <path d="M-15 9.5a8.8 8.8 0 0 1-2.9-13.7l3.6-6.2a8.8 8.8 0 0 1 12-3.2"/>
          <path d="M-17 -9a8.8 8.8 0 0 1 10.5-9.4l7.2 0a8.8 8.8 0 0 1 8.8 8.8"/>
          <polygon points="0,-7.5 6.5,-3.8 6.5,3.8 0,7.5 -6.5,3.8 -6.5,-3.8" stroke-width="2.6"/>
        </g>
      </svg>`;
    }

    case 'antigravity': {
      // Crisp white rounded tile with multicolored Antigravity A-arch ribbon (matching overview.png)
      const id = nextUid('agy');
      const bg = tintOverride || '#FFFFFF';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs>
          <linearGradient id="${id}" x1="12" y1="50" x2="52" y2="14" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stop-color="#34A853"/>
            <stop offset="30%" stop-color="#FBBC05"/>
            <stop offset="58%" stop-color="#EA4335"/>
            <stop offset="100%" stop-color="#4285F4"/>
          </linearGradient>
        </defs>
        <rect width="64" height="64" rx="14.4" fill="${bg}"/>
        <path d="M15 48.5C21 36 26.5 14 32 14C37.5 14 43 36 49 48.5C45 45.5 39.5 39 32 39C24.5 39 19 45.5 15 48.5Z" fill="url(#${id})"/>
        <path d="M24 35.5C27 26.5 29.8 19.5 32 19.5C34.2 19.5 37 26.5 40 35.5C37.2 34 34.8 33.2 32 33.2C29.2 33.2 26.8 34 24 35.5Z" fill="${bg}"/>
      </svg>`;
    }

    case 'geminiApp': {
      // Crisp white rounded tile with multicolored 4-point Gemini sparkle star (matching overview.png)
      const id = nextUid('gem');
      const bg = tintOverride || '#FFFFFF';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs>
          <linearGradient id="${id}" x1="12" y1="12" x2="52" y2="52" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stop-color="#EA4335"/>
            <stop offset="32%" stop-color="#FBBC05"/>
            <stop offset="65%" stop-color="#34A853"/>
            <stop offset="100%" stop-color="#4285F4"/>
          </linearGradient>
        </defs>
        <rect width="64" height="64" rx="14.4" fill="${bg}"/>
        <path d="M32 9C33.8 22.8 41.2 30.2 55 32C41.2 33.8 33.8 41.2 32 55C30.2 41.2 22.8 33.8 9 32C22.8 30.2 30.2 22.8 32 9Z" fill="url(#${id})"/>
      </svg>`;
    }

    case 'geminiCLI': {
      // Vibrant Google Blue terminal tile (matching overview.png)
      const tint = tintOverride || '#1A73E8';
      const id = nextUid('gcli');
      const top = mixHex(tint, '#FFFFFF', 0.1);
      const bottom = mixHex(tint, '#000000', 0.14);
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <rect x="12" y="16" width="40" height="32" rx="5.5" fill="#FFFFFF"/>
        <path d="M19 25l8 7-8 7" fill="none" stroke="${tint}" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>
        <line x1="30" y1="39" x2="43" y2="39" stroke="${tint}" stroke-width="4" stroke-linecap="round"/>
      </svg>`;
    }

    case 'grokBuild': {
      // Exact official xAI Grok SVG mark from AgentMarkShape.swift!
      const tint = tintOverride || '#475569';
      const id = nextUid('grok');
      const top = mixHex(tint, '#FFFFFF', 0.1);
      const bottom = mixHex(tint, '#000000', 0.12);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <svg x="13" y="13" width="38" height="38" viewBox="56 56 400 400">
          <path d="${XAI_GROK_PATHS[0]}" fill="${fg}"/>
          <path d="${XAI_GROK_PATHS[1]}" fill="${fg}"/>
        </svg>
      </svg>`;
    }

    case 'grokBot': {
      // Friendly Grok Bot head/visor icon (matching overview.png)
      const bg = tintOverride || '#1F2128';
      const id = nextUid('gbot');
      const top = mixHex(bg, '#FFFFFF', 0.12);
      const bottom = mixHex(bg, '#000000', 0.16);
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <path d="M16 34c0-10.5 7.2-17 16-17s16 6.5 16 17c0 7.2-4.5 13-16 13s-16-5.8-16-13z" fill="#F2F2F5"/>
        <rect x="20" y="25" width="24" height="12.5" rx="6.2" fill="#18181D"/>
        <circle cx="27.5" cy="31.2" r="2.7" fill="#FFFFFF"/>
        <circle cx="36.5" cy="31.2" r="2.7" fill="#FFFFFF"/>
      </svg>`;
    }

    case 'openCode': {
      // Neutral grey tile with bold white {} braces (matching overview.png)
      const tint = tintOverride || '#6B7280';
      const id = nextUid('oc');
      const top = mixHex(tint, '#FFFFFF', 0.1);
      const bottom = mixHex(tint, '#000000', 0.12);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <path d="M25.5 17.5c-3.8 0-5.5 2-5.5 5.2v5.3c0 2.2-1.4 3.6-4 4 2.6.4 4 1.8 4 4v5.3c0 3.2 1.7 5.2 5.5 5.2M38.5 17.5c3.8 0 5.5 2 5.5 5.2v5.3c0 2.2 1.4 3.6 4 4-2.6.4-4 1.8-4 4v5.3c0 3.2-1.7 5.2-5.5 5.2" fill="none" stroke="${fg}" stroke-width="4.2" stroke-linecap="round" stroke-linejoin="round"/>
      </svg>`;
    }

    case 'cursor': {
      // Sleek dark Cursor isometric cube/pointer icon (matching overview.png)
      const bg = tintOverride || '#18181B';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <rect width="64" height="64" rx="14.4" fill="${bg}"/>
        <polygon points="32,12 50,22.5 50,41.5 32,52 14,41.5 14,22.5" fill="#2A2A30" stroke="rgba(255,255,255,0.18)" stroke-width="1.5"/>
        <polygon points="32,12 50,22.5 32,33 14,22.5" fill="#FFFFFF"/>
        <polygon points="32,33 50,22.5 50,41.5 32,52" fill="#9CA3AF"/>
        <polygon points="32,33 32,52 14,41.5 14,22.5" fill="#4B5563"/>
      </svg>`;
    }

    case 'windsurf': {
      const tint = tintOverride || '#0EA5A4';
      const id = nextUid('ws');
      const top = mixHex(tint, '#FFFFFF', 0.1);
      const bottom = mixHex(tint, '#000000', 0.14);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <path d="M16 42c6-18 14-24 22-24-4 7-4 12 4 12 4 0 6 3 6 6-7 0-12 6-18 6-6 0-9-3-14 0z" fill="${fg}"/>
      </svg>`;
    }

    case 'gitHubCopilot': {
      const tint = tintOverride || '#6E40C9';
      const id = nextUid('gh');
      const top = mixHex(tint, '#FFFFFF', 0.1);
      const bottom = mixHex(tint, '#000000', 0.16);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <path d="M14 35c0-10 7.2-16 18-16s18 6 18 16v3a8 8 0 0 1-8 8H22a8 8 0 0 1-8-8v-3z" fill="none" stroke="${fg}" stroke-width="3.4"/>
        <rect x="20" y="29" width="24" height="10" rx="5" fill="${fg}"/>
        <circle cx="27" cy="34" r="2.2" fill="${tint}"/>
        <circle cx="37" cy="34" r="2.2" fill="${tint}"/>
      </svg>`;
    }

    case 'museCode': {
      // Meta blue (#0668E1) rounded tile with crisp Meta Muse infinity + spark emblem
      const tint = tintOverride || '#0668E1';
      const id = nextUid('muse');
      const top = mixHex(tint, '#FFFFFF', 0.12);
      const bottom = mixHex(tint, '#000000', 0.14);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <svg x="10" y="10" width="44" height="44" viewBox="0 0 100 100">
          <path d="${META_MUSE_PATHS[0]}" fill="${fg}"/>
          <path d="${META_MUSE_PATHS[1]}" fill="${fg}"/>
        </svg>
      </svg>`;
    }

    case 'openRouter':
    case 'openRouterCredits':
    case 'openRouterKey': {
      const tint = tintOverride || '#6366F1';
      const id = nextUid('or');
      const top = mixHex(tint, '#FFFFFF', 0.1);
      const bottom = mixHex(tint, '#000000', 0.14);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <path d="M14 32h11c5 0 7-11 14-11h9m0 0l-5-5m5 5l-5 5M25 32c5 0 7 11 14 11h9m0 0l-5-5m5 5l-5 5" fill="none" stroke="${fg}" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"/>
      </svg>`;
    }

    case 'deepSeek':
    case 'deepseekAccount': {
      const tint = tintOverride || '#2563EB';
      const id = nextUid('ds');
      const top = mixHex(tint, '#FFFFFF', 0.12);
      const bottom = mixHex(tint, '#000000', 0.14);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <path d="M16 37c0-9 7.5-16 17-16 7 0 11 4.2 13 8 3-1 5.5-3 6-6 0 7-2 11-5 13.5 0 5.5-5.5 10.5-15 10.5-9.5 0-16-4.5-16-10z" fill="${fg}"/>
        <circle cx="26" cy="33" r="2.2" fill="${tint}"/>
      </svg>`;
    }

    case 'moonshot':
    case 'moonshotCN':
    case 'moonshotInternational':
    case 'kimi': {
      const tint = tintOverride || '#1E293B';
      const id = nextUid('ms');
      const top = mixHex(tint, '#FFFFFF', 0.14);
      const bottom = mixHex(tint, '#000000', 0.16);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <path d="M43 39.5A14.5 14.5 0 1 1 26.5 16a11.5 11.5 0 0 0 16.5 23.5z" fill="${fg}"/>
        <circle cx="42" cy="21" r="2.5" fill="${fg}"/>
      </svg>`;
    }

    case 'siliconFlow':
    case 'siliconFlowAccount': {
      const tint = tintOverride || '#7C3AED';
      const id = nextUid('sf');
      const top = mixHex(tint, '#FFFFFF', 0.12);
      const bottom = mixHex(tint, '#000000', 0.14);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <path d="M32 14S19 29.5 19 38a13 13 0 0 0 26 0c0-8.5-13-24-13-24z" fill="none" stroke="${fg}" stroke-width="3.6" stroke-linejoin="round"/>
        <path d="M26 39c0 3.3 2.7 6 6 6" fill="none" stroke="${fg}" stroke-width="3.2" stroke-linecap="round"/>
      </svg>`;
    }

    case 'manual': {
      const tint = tintOverride || '#8E8E93';
      const id = nextUid('man');
      const top = mixHex(tint, '#FFFFFF', 0.1);
      const bottom = mixHex(tint, '#000000', 0.12);
      const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
      return `<svg class="provider-icon-svg" width="${size}" height="${size}" viewBox="0 0 64 64" aria-hidden="true">
        <defs><linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="${top}"/><stop offset="100%" stop-color="${bottom}"/></linearGradient></defs>
        <rect width="64" height="64" rx="14.4" fill="url(#${id})"/>
        <g stroke="${fg}" stroke-width="3.4" stroke-linecap="round">
          <line x1="16" y1="22" x2="48" y2="22"/>
          <line x1="16" y1="32" x2="48" y2="32"/>
          <line x1="16" y1="42" x2="48" y2="42"/>
        </g>
        <circle cx="26" cy="22" r="4" fill="${fg}"/>
        <circle cx="38" cy="32" r="4" fill="${fg}"/>
        <circle cx="28" cy="42" r="4" fill="${fg}"/>
      </svg>`;
    }

    default:
      return null;
  }
}

export function renderProviderIcon(opts: {
  kind: ProviderKind;
  templateId?: string | null;
  symbolOverride?: string | null;
  tintOverride?: string | null;
  size: number;
}): string {
  const { kind, templateId, symbolOverride, size } = opts;
  const safeTintOverride = sanitizeTintHex(opts.tintOverride);
  const template = getAgentTemplate(templateId);
  const desc = getProviderDescriptor(kind);
  const tint = safeTintOverride || template?.tintHex || desc.tintHex;

  // 1. User picked an explicit symbol override
  if (symbolOverride && symbolOverride.trim()) {
    const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
    const glyphSize = Math.round(size * 0.52);
    const offset = ((size - glyphSize) / 2).toFixed(2);
    const glyph = renderSymbolGlyphSvg(symbolOverride.trim(), fg, glyphSize).replace(
      '<svg ',
      `<svg x="${offset}" y="${offset}" `
    );
    return renderGradientTile(size, tint, glyph);
  }

  // 2. Custom brand SVG tile
  const brandKey = template?.id ?? kind;
  const brand = renderBrandIcon(brandKey, size, safeTintOverride);
  if (brand) return brand;

  // 3. Fallback tinted gradient tile with provider's fallbackSymbol
  const symbol = template?.fallbackSymbol ?? desc.fallbackSymbol;
  const fg = iconGlyphUsesWhite(tint) ? '#FFFFFF' : '#111111';
  const glyphSize = Math.round(size * 0.52);
  const offset = ((size - glyphSize) / 2).toFixed(2);
  const glyph = renderSymbolGlyphSvg(symbol, fg, glyphSize).replace(
    '<svg ',
    `<svg x="${offset}" y="${offset}" `
  );
  return renderGradientTile(size, tint, glyph);
}

export function renderAccountIcon(account: AgentAccount, size: number): string {
  const id = getAccountIdentity(account);
  return renderProviderIcon({
    kind: account.provider,
    templateId: id.templateId,
    symbolOverride: account.symbolName,
    tintOverride: account.tintHex,
    size,
  });
}

/** Cupo official app icon (matching desktop/packaging/icons/cupo.svg) */
export function renderCupoAppIcon(size = 84): string {
  const idBg = nextUid('cupo-bg');
  const idArc = nextUid('cupo-arc');
  return `<svg width="${size}" height="${size}" viewBox="0 0 128 128" role="img" aria-label="Cupo">
    <defs>
      <linearGradient id="${idBg}" x1="12" y1="12" x2="116" y2="116" gradientUnits="userSpaceOnUse">
        <stop offset="0%" stop-color="#23265A"/>
        <stop offset="100%" stop-color="#0A0B1E"/>
      </linearGradient>
      <linearGradient id="${idArc}" x1="64" y1="30" x2="30" y2="64" gradientUnits="userSpaceOnUse">
        <stop offset="0%" stop-color="#34D399"/>
        <stop offset="55%" stop-color="#FBBF24"/>
        <stop offset="100%" stop-color="#F9623E"/>
      </linearGradient>
    </defs>
    <rect x="8" y="8" width="112" height="112" rx="25" fill="url(#${idBg})" stroke="rgba(255,255,255,0.12)" stroke-width="1.5"/>
    <circle cx="64" cy="64" r="30" fill="none" stroke="rgba(255,255,255,0.14)" stroke-width="12"/>
    <path d="M 64 34 A 30 30 0 1 1 34 64" fill="none" stroke="url(#${idArc})" stroke-width="12" stroke-linecap="round"/>
    <circle cx="34" cy="64" r="4.5" fill="#FFFFFF"/>
  </svg>`;
}

/** Small UI chrome SVG icons */
export function uiIcon(
  name:
    | 'search'
    | 'grid'
    | 'refresh'
    | 'plus'
    | 'pencil'
    | 'more'
    | 'settings'
    | 'external'
    | 'warning'
    | 'needsAuth'
    | 'unavailable'
    | 'pause'
    | 'check'
    | 'checkCircle'
    | 'close'
    | 'back'
    | 'window'
    | 'trash'
    | 'copy'
    | 'flame'
    | 'trendUp'
    | 'alertCircle'
    | 'octagonX'
    | 'moon'
    | 'clock'
    | 'bell'
    | 'shield'
    | 'info'
    | 'bar'
    | 'sliders'
    | 'lock'
    | 'unlock'
    | 'brain'
    | 'folder'
    | 'download'
    | 'upload'
    | 'radar',
  size = 16,
  extraClass = ''
): string {
  const cls = extraClass ? ` class="ui-icon ${escapeHtml(extraClass)}"` : ' class="ui-icon"';
  const wrap = (inner: string, strokeWidth = 1.75) =>
    `<svg${cls} width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${strokeWidth}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${inner}</svg>`;

  switch (name) {
    case 'search':
      return wrap('<circle cx="11" cy="11" r="7"/><path d="M20 20l-3.8-3.8"/>');
    case 'grid':
      return wrap('<rect x="3.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="13.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="3.5" y="13.5" width="7" height="7" rx="1.5"/><rect x="13.5" y="13.5" width="7" height="7" rx="1.5"/>');
    case 'refresh':
      return wrap('<path d="M20 11a8 8 0 1 0 2 5.3"/><path d="M20 4v7h-7"/>');
    case 'plus':
      return wrap('<path d="M12 5v14M5 12h14"/>');
    case 'pencil':
      return wrap('<path d="M16.8 3.8a2.1 2.1 0 0 1 3 3L8.2 18.4l-4.2 1.2 1.2-4.2L16.8 3.8z"/>');
    case 'more':
      return wrap('<circle cx="5.5" cy="12" r="1.5" fill="currentColor" stroke="none"/><circle cx="12" cy="12" r="1.5" fill="currentColor" stroke="none"/><circle cx="18.5" cy="12" r="1.5" fill="currentColor" stroke="none"/>');
    case 'settings':
      return wrap('<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.85 1 1.51 1H21a2 2 0 1 1 0 4h-.09c-.66 0-1.25.4-1.51 1z"/>');
    case 'external':
      return wrap('<path d="M14 4h6v6M10 14L20 4"/><path d="M18 13v5a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h5"/>');
    case 'warning':
      return `<svg${cls} width="${size}" height="${size}" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M10.3 3.9L1.8 18.5A2 2 0 0 0 3.5 21.5h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0zM12 9a1 1 0 0 1 1 1v4a1 1 0 1 1-2 0v-4a1 1 0 0 1 1-1zm0 8.8a1.2 1.2 0 1 1 0-2.4 1.2 1.2 0 0 1 0 2.4z"/></svg>`;
    case 'needsAuth':
      return wrap('<circle cx="10" cy="8" r="3.5"/><path d="M3.5 19c.6-3.2 3.2-5 6.5-5 1.2 0 2.3.2 3.2.7"/><circle cx="17.5" cy="16.5" r="4.5" fill="currentColor" stroke="none"/><path d="M17.5 14.3v2.5" stroke="#161618" stroke-width="1.8"/><circle cx="17.5" cy="18.7" r="0.8" fill="#161618" stroke="none"/>');
    case 'unavailable':
      return wrap('<circle cx="12" cy="12" r="9"/><path d="M8 12h8"/>');
    case 'pause':
      return wrap('<circle cx="12" cy="12" r="9"/><path d="M10 9v6M14 9v6"/>');
    case 'check':
      return wrap('<path d="M5 13l4.5 4.5L19 7.5"/>', 2.1);
    case 'checkCircle':
      return `<svg${cls} width="${size}" height="${size}" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 2a10 10 0 1 0 0 20 10 10 0 0 0 0-20zm4.7 7.7l-5.5 5.8a1 1 0 0 1-1.45 0l-2.45-2.5a1 1 0 1 1 1.44-1.39l1.73 1.76 4.78-5.04a1 1 0 1 1 1.45 1.37z"/></svg>`;
    case 'close':
      return wrap('<path d="M6 6l12 12M18 6L6 18"/>');
    case 'back':
      return wrap('<path d="M15 6l-6 6 6 6"/>');
    case 'window':
      return wrap('<rect x="3" y="4.5" width="18" height="15" rx="2.5"/><path d="M3 9.5h18"/><circle cx="6.2" cy="7" r="0.8" fill="currentColor" stroke="none"/><circle cx="8.8" cy="7" r="0.8" fill="currentColor" stroke="none"/>');
    case 'trash':
      return wrap('<path d="M4 7h16M9 7V4.5h6V7M6 7l1 13a1.5 1.5 0 0 0 1.5 1.5h7A1.5 1.5 0 0 0 17 20l1-13"/>');
    case 'copy':
      return wrap('<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>');
    case 'flame':
      return wrap('<path d="M12 2.8c1.5 3.6 5.5 5.4 5.5 10.2a5.5 5.5 0 1 1-11 0c0-2.5 1.2-4.6 2.8-6.4.2 1.8 1.2 2.8 2.2 3.1-.5-2.4-.5-4.9.5-6.9z"/>');
    case 'trendUp':
      return wrap('<path d="M4 17l5.5-5.5 4 4L20 9"/><path d="M15 9h5v5"/>');
    case 'alertCircle':
      return wrap('<circle cx="12" cy="12" r="9"/><path d="M12 8v4.5M12 16h.01"/>');
    case 'octagonX':
      return wrap('<polygon points="7.9 3 16.1 3 21 7.9 21 16.1 16.1 21 7.9 21 3 16.1 3 7.9 7.9 3"/><path d="M9.5 9.5l5 5M14.5 9.5l-5 5"/>');
    case 'moon':
      return wrap('<path d="M19 14.5A7.5 7.5 0 1 1 9.5 5a6 6 0 0 0 9.5 9.5z"/>');
    case 'clock':
      return wrap('<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3.5 2"/>');
    case 'bell':
      return wrap('<path d="M18 15H6c1.2-1.2 2-2.6 2-5a4 4 0 1 1 8 0c0 2.4.8 3.8 2 5z"/><path d="M10 18a2 2 0 0 0 4 0"/>');
    case 'shield':
      return wrap('<path d="M12 3l7.5 3v5.5c0 4.6-3.2 8.4-7.5 9.5-4.3-1.1-7.5-4.9-7.5-9.5V6L12 3z"/>');
    case 'info':
      return wrap('<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/>');
    case 'bar':
      return wrap('<rect x="3" y="4" width="18" height="16" rx="2.5"/><path d="M3 9h18"/>');
    case 'sliders':
      return wrap('<path d="M4 7h16M4 12h16M4 17h16"/><circle cx="9" cy="7" r="2" fill="currentColor" stroke="none"/><circle cx="15" cy="12" r="2" fill="currentColor" stroke="none"/><circle cx="10" cy="17" r="2" fill="currentColor" stroke="none"/>');
    case 'lock':
      return wrap('<rect x="5" y="11" width="14" height="9.5" rx="2"/><path d="M8.5 11V8a3.5 3.5 0 1 1 7 0v3"/>');
    case 'unlock':
      return wrap('<rect x="5" y="11" width="14" height="9.5" rx="2"/><path d="M8.5 11V8a3.5 3.5 0 0 1 6.7-1.4"/>');
    case 'brain':
      return wrap('<path d="M9.5 4.5a3 3 0 0 0-3 3c0 .4.1.8.2 1.1A3.2 3.2 0 0 0 4 11.7c0 1.4.9 2.6 2.2 3a3 3 0 0 0 2.8 4.3h1V4.5h-.5zm5 0a3 3 0 0 1 3 3c0 .4-.1.8-.2 1.1A3.2 3.2 0 0 1 20 11.7c0 1.4-.9 2.6-2.2 3a3 3 0 0 1-2.8 4.3h-1V4.5h.5z"/>');
    case 'folder':
      return wrap('<path d="M3.5 7.5A2 2 0 0 1 5.5 5.5h4l2 2h7a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2v-10z"/>');
    case 'download':
      return wrap('<path d="M12 4v11m0 0l-4-4m4 4l4-4M4 19h16"/>');
    case 'upload':
      return wrap('<path d="M12 15V4m0 0l-4 4m4-4l4 4M4 19h16"/>');
    case 'radar':
      return wrap('<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><path d="M12 12l5.5-5.5"/>');
  }
}
