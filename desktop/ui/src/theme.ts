import type { AppAppearance, OmarchyTheme } from './types';

export const OMARCHY_PRESETS: Record<string, OmarchyTheme> = {
  'tokyo-night': {
    name: 'Tokyo Night',
    bgCanvas: '#1a1b26',
    bgSidebar: '#16161e',
    bgCard: '#1f2335',
    bgElevated: '#292e42',
    borderHairline: 'rgba(192, 202, 245, 0.12)',
    textPrimary: '#c0caf5',
    textSecondary: '#7aa2f7',
    accent: '#7aa2f7',
  },
  catppuccin: {
    name: 'Catppuccin Mocha',
    bgCanvas: '#1e1e2e',
    bgSidebar: '#181825',
    bgCard: '#24273a',
    bgElevated: '#313244',
    borderHairline: 'rgba(205, 214, 244, 0.11)',
    textPrimary: '#cdd6f4',
    textSecondary: '#a6adc8',
    accent: '#cba6f7',
  },
  gruvbox: {
    name: 'Gruvbox Dark',
    bgCanvas: '#282828',
    bgSidebar: '#1d2021',
    bgCard: '#32302f',
    bgElevated: '#3c3836',
    borderHairline: 'rgba(235, 219, 178, 0.12)',
    textPrimary: '#ebdbb2',
    textSecondary: '#bdae93',
    accent: '#fe8019',
  },
  nord: {
    name: 'Nord',
    bgCanvas: '#2e3440',
    bgSidebar: '#272c36',
    bgCard: '#3b4252',
    bgElevated: '#434c5e',
    borderHairline: 'rgba(236, 239, 244, 0.11)',
    textPrimary: '#eceff4',
    textSecondary: '#d8dee9',
    accent: '#88c0d0',
  },
  'rose-pine': {
    name: 'Rosé Pine',
    bgCanvas: '#191724',
    bgSidebar: '#1f1d2e',
    bgCard: '#26233a',
    bgElevated: '#312e45',
    borderHairline: 'rgba(224, 222, 244, 0.12)',
    textPrimary: '#e0def4',
    textSecondary: '#908caa',
    accent: '#ebbcba',
  },
  kanagawa: {
    name: 'Kanagawa',
    bgCanvas: '#1f1f28',
    bgSidebar: '#16161d',
    bgCard: '#2a2a37',
    bgElevated: '#363646',
    borderHairline: 'rgba(220, 215, 186, 0.11)',
    textPrimary: '#dcd7ba',
    textSecondary: '#9cabca',
    accent: '#7e9cd8',
  },
  everforest: {
    name: 'Everforest',
    bgCanvas: '#2d353b',
    bgSidebar: '#232a2e',
    bgCard: '#343f44',
    bgElevated: '#3d484d',
    borderHairline: 'rgba(211, 198, 170, 0.12)',
    textPrimary: '#d3c6aa',
    textSecondary: '#9da9a0',
    accent: '#a7c080',
  },
  'matte-black': {
    name: 'Matte Black',
    bgCanvas: '#0e0e10',
    bgSidebar: '#0a0a0c',
    bgCard: '#161619',
    bgElevated: '#1f1f24',
    borderHairline: 'rgba(255, 255, 255, 0.08)',
    textPrimary: '#f2f2f5',
    textSecondary: '#8e8e98',
    accent: '#e5e5ea',
  },
};

const OMARCHY_CSS_VARS = [
  '--bg-canvas',
  '--bg-sidebar',
  '--bg-card',
  '--bg-elevated',
  '--border-hairline',
  '--text-primary',
  '--text-secondary',
  '--accent',
] as const;

export function resolveEffectiveTheme(
  appearance: AppAppearance,
  prefersDark = true
): 'dark' | 'light' | 'omarchy' {
  if (appearance === 'omarchy') return 'omarchy';
  if (appearance === 'light') return 'light';
  if (appearance === 'dark') return 'dark';
  return prefersDark ? 'dark' : 'light';
}

export function applyTheme(
  appearance: AppAppearance,
  omarchyTheme?: OmarchyTheme | null,
  root: HTMLElement = document.documentElement
): 'dark' | 'light' | 'omarchy' {
  const prefersDark =
    typeof window !== 'undefined' && typeof window.matchMedia === 'function'
      ? window.matchMedia('(prefers-color-scheme: dark)').matches
      : true;

  const effective = resolveEffectiveTheme(appearance, prefersDark);

  // Clear any prior Omarchy overrides before applying
  for (const prop of OMARCHY_CSS_VARS) {
    root.style.removeProperty(prop);
  }

  if (effective === 'omarchy') {
    const active = omarchyTheme ?? OMARCHY_PRESETS['tokyo-night'];
    root.dataset.theme = active.isLight ? 'light' : 'dark';
    root.dataset.omarchy = active.name;
    root.style.setProperty('--bg-canvas', active.bgCanvas);
    root.style.setProperty('--bg-sidebar', active.bgSidebar);
    root.style.setProperty('--bg-card', active.bgCard);
    root.style.setProperty('--bg-elevated', active.bgElevated);
    root.style.setProperty('--border-hairline', active.borderHairline);
    root.style.setProperty('--text-primary', active.textPrimary);
    root.style.setProperty('--text-secondary', active.textSecondary);
    root.style.setProperty('--accent', active.accent);
  } else {
    delete root.dataset.omarchy;
    root.dataset.theme = effective;
  }

  return effective;
}

export function hexToRgb(hex: string): { r: number; g: number; b: number } | null {
  const clean = hex.trim().replace(/^#/, '');
  if (!/^[0-9a-fA-F]{6}$/.test(clean)) return null;
  const num = parseInt(clean, 16);
  return {
    r: (num >> 16) & 255,
    g: (num >> 8) & 255,
    b: num & 255,
  };
}

export function mixHex(hex: string, target: '#FFFFFF' | '#000000', amount: number): string {
  const rgb = hexToRgb(hex);
  if (!rgb) return hex;
  const t = target === '#FFFFFF' ? 255 : 0;
  const clamp = (v: number) => Math.max(0, Math.min(255, Math.round(v)));
  const r = clamp(rgb.r + (t - rgb.r) * amount);
  const g = clamp(rgb.g + (t - rgb.g) * amount);
  const b = clamp(rgb.b + (t - rgb.b) * amount);
  return `#${((1 << 24) | (r << 16) | (g << 8) | b).toString(16).slice(1).toUpperCase()}`;
}

/** WCAG contrast check matching Swift IconGlyph.swift (minimumContrast = 3.0) */
export function iconGlyphUsesWhite(tintHex: string): boolean {
  const rgb = hexToRgb(tintHex);
  if (!rgb) return true;
  const lin = (c: number) => {
    const v = c / 255;
    return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
  };
  const lum = 0.2126 * lin(rgb.r) + 0.7152 * lin(rgb.g) + 0.0722 * lin(rgb.b);
  const contrastWithWhite = (1 + 0.05) / (lum + 0.05);
  return contrastWithWhite >= 3.0;
}
