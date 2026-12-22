import { describe, expect, it } from 'vitest';
import { normalizeOmarchyTheme } from '../ipc';
import { applyTheme, iconGlyphUsesWhite, OMARCHY_PRESETS } from '../theme';

describe('Theme & Omarchy dynamic CSS custom properties', () => {
  it('applies Omarchy theme CSS variables dynamically and clears them on Light/Dark switch', () => {
    const root = document.createElement('html');
    const eff = applyTheme('omarchy', OMARCHY_PRESETS.gruvbox, root);
    expect(eff).toBe('omarchy');
    expect(root.dataset.omarchy).toBe('Gruvbox Dark');
    expect(root.style.getPropertyValue('--bg-canvas')).toBe('#282828');
    expect(root.style.getPropertyValue('--bg-sidebar')).toBe('#1d2021');
    expect(root.style.getPropertyValue('--bg-card')).toBe('#32302f');
    expect(root.style.getPropertyValue('--bg-elevated')).toBe('#3c3836');
    expect(root.style.getPropertyValue('--text-primary')).toBe('#ebdbb2');
    expect(root.style.getPropertyValue('--accent')).toBe('#fe8019');

    // Switching back to Light cleans Omarchy overrides cleanly
    const light = applyTheme('light', OMARCHY_PRESETS.gruvbox, root);
    expect(light).toBe('light');
    expect(root.dataset.theme).toBe('light');
    expect(root.dataset.omarchy).toBeUndefined();
    expect(root.style.getPropertyValue('--bg-canvas')).toBe('');
  });

  it('normalizes snake_case and camelCase omarchy_theme payloads from Rust backend', () => {
    const theme = normalizeOmarchyTheme({
      name: 'Catppuccin Mocha',
      bg_canvas: '#1e1e2e',
      bg_sidebar: '#181825',
      bg_card: '#24273a',
      bg_elevated: '#313244',
      border_hairline: 'rgba(205,214,244,0.11)',
      text_primary: '#cdd6f4',
      text_secondary: '#a6adc8',
      accent: '#cba6f7',
    });
    expect(theme).not.toBeNull();
    expect(theme!.bgCanvas).toBe('#1e1e2e');
    expect(theme!.accent).toBe('#cba6f7');

    // Exact cupo-core::omarchy::OmarchyTheme JSON shape (camelCase *Hex + isDark + RgbColor objects)
    const rustPayload = normalizeOmarchyTheme({
      detected: true,
      themeName: 'catppuccin-mocha',
      isDark: true,
      background: { r: 30, g: 30, b: 46 },
      surface: { r: 38, g: 39, b: 56 },
      backgroundHex: '#1e1e2e',
      surfaceHex: '#262738',
      foregroundHex: '#cdd6f4',
      mutedHex: '#9399b2',
      accentHex: '#89b4fa',
      borderHex: '#89b4fa',
    });
    expect(rustPayload).not.toBeNull();
    expect(rustPayload!.name).toBe('catppuccin-mocha');
    expect(rustPayload!.isLight).toBe(false);
    expect(rustPayload!.bgCanvas).toBe('#1e1e2e');
    expect(rustPayload!.bgCard).toBe('#262738');
    expect(rustPayload!.textPrimary).toBe('#cdd6f4');
    expect(rustPayload!.textSecondary).toBe('#9399b2');
    expect(rustPayload!.accent).toBe('#89b4fa');
    expect(rustPayload!.borderHairline).toContain('rgba(137, 180, 250');
  });

  it('chooses white or dark glyph contrast using WCAG 3.0 threshold', () => {
    expect(iconGlyphUsesWhite('#1A73E8')).toBe(true);
    expect(iconGlyphUsesWhite('#475569')).toBe(true);
    expect(iconGlyphUsesWhite('#FFCC00')).toBe(false);
    expect(iconGlyphUsesWhite('#FFFFFF')).toBe(false);
  });
});
