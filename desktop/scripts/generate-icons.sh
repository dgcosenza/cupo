#!/usr/bin/env bash
# Generates the cross-platform Cupo icon suite (SVG, PNGs for Tauri v2 & Linux
# hicolor icon theme, and multi-resolution Windows .ico) matching macOS
# Scripts/make-icon.swift and Resources/AppIcon.icns.
#
# Usage:
#   desktop/scripts/generate-icons.sh [--from-svg]
#
# On macOS (default), PNGs are extracted directly from Resources/AppIcon.icns
# via iconutil so 16px and 32px keep their exact thicker-stroke CoreGraphics
# rendering. Pass --from-svg (or run on Linux) to rasterize from cupo.svg via
# rsvg-convert or ImageMagick.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
ICONS_DIR="$REPO_ROOT/desktop/packaging/icons"
ICNS_PATH="$REPO_ROOT/Resources/AppIcon.icns"

FROM_SVG=0
for arg in "$@"; do
  case "$arg" in
    --from-svg)
      FROM_SVG=1
      ;;
    -h|--help)
      sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'error: unknown argument: %s\n' "$arg" >&2
      exit 2
      ;;
  esac
done

mkdir -p "$ICONS_DIR"

# 1. Generate crisp cupo.svg directly from the exact geometry & palette in
#    Scripts/make-icon.swift (1024 canvas, indigo->navy tile, radial glow,
#    270-degree emerald->amber->orange-red gauge arc, white leading dot).
python3 - "$ICONS_DIR/cupo.svg" <<'PYEOF'
import math
import sys

out_path = sys.argv[1]

# Exact constants from Scripts/make-icon.swift
CANVAS = 1024.0
CX = 512.0
CY = 512.0
INSET = 100.0
SIDE = CANVAS - 2 * INSET  # 824
RX = 185.0
RING_OUTER = 520.0
STROKE = 88.0
RING_RADIUS = (RING_OUTER - STROKE) / 2.0  # 216.0
CAP_RADIUS = STROKE / 2.0  # 44.0
DOT_RADIUS = 32.0
SEGMENTS = 90
OVERLAP_FRAC = 0.004

GREEN = (0x34, 0xD3, 0x99)
YELLOW = (0xFB, 0xBF, 0x24)
ORANGE_RED = (0xF9, 0x62, 0x3E)


def mix(a, b, t):
    return tuple(round(x + (y - x) * t) for x, y in zip(a, b))


def gauge_hex(t):
    t = max(0.0, min(1.0, t))
    rgb = mix(GREEN, YELLOW, t * 2.0) if t <= 0.5 else mix(YELLOW, ORANGE_RED, (t - 0.5) * 2.0)
    return f"#{rgb[0]:02X}{rgb[1]:02X}{rgb[2]:02X}"


def arc_point(t):
    # Starts at 12 o'clock (-pi/2) and sweeps 270 deg (1.5*pi) clockwise to 9 o'clock (pi).
    angle = -math.pi / 2.0 + t * 1.5 * math.pi
    return (CX + RING_RADIUS * math.cos(angle), CY + RING_RADIUS * math.sin(angle))


arc_lines = []
for idx in range(SEGMENTS):
    t0 = idx / SEGMENTS
    t1 = min(1.0, (idx + 1) / SEGMENTS + OVERLAP_FRAC)
    x0, y0 = arc_point(t0)
    x1, y1 = arc_point(t1)
    color = gauge_hex((t0 + t1) / 2.0)
    arc_lines.append(
        f'    <path d="M {x0:.3f} {y0:.3f} A {RING_RADIUS:.1f} {RING_RADIUS:.1f} 0 0 1 {x1:.3f} {y1:.3f}" stroke="{color}"/>'
    )

svg = f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024" role="img" aria-label="Cupo">
  <title>Cupo</title>
  <defs>
    <filter id="tile-shadow" x="-10%" y="-10%" width="120%" height="125%">
      <feDropShadow dx="0" dy="12" stdDeviation="12" flood-color="#000000" flood-opacity="0.35"/>
    </filter>
    <linearGradient id="tile-bg" x1="{INSET:.0f}" y1="{INSET:.0f}" x2="{CANVAS - INSET:.0f}" y2="{CANVAS - INSET:.0f}" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#23265A"/>
      <stop offset="100%" stop-color="#0A0B1E"/>
    </linearGradient>
    <radialGradient id="tile-glow" cx="512" cy="512" r="480" gradientUnits="userSpaceOnUse">
      <stop offset="0%" stop-color="#5B61D8" stop-opacity="0.35"/>
      <stop offset="100%" stop-color="#5B61D8" stop-opacity="0"/>
    </radialGradient>
    <clipPath id="tile-clip">
      <rect x="{INSET:.0f}" y="{INSET:.0f}" width="{SIDE:.0f}" height="{SIDE:.0f}" rx="{RX:.0f}" ry="{RX:.0f}"/>
    </clipPath>
  </defs>

  <!-- Rounded tile with drop shadow, indigo-to-navy gradient, and soft radial glow -->
  <rect x="{INSET:.0f}" y="{INSET:.0f}" width="{SIDE:.0f}" height="{SIDE:.0f}" rx="{RX:.0f}" ry="{RX:.0f}" fill="#0A0B1E" filter="url(#tile-shadow)"/>
  <g clip-path="url(#tile-clip)">
    <rect x="{INSET:.0f}" y="{INSET:.0f}" width="{SIDE:.0f}" height="{SIDE:.0f}" fill="url(#tile-bg)"/>
    <circle cx="512" cy="512" r="480" fill="url(#tile-glow)"/>
  </g>

  <!-- Background ring track -->
  <circle cx="512" cy="512" r="{RING_RADIUS:.0f}" fill="none" stroke="#FFFFFF" stroke-opacity="0.14" stroke-width="{STROKE:.0f}"/>

  <!-- Round end caps beneath the 270-degree gradient arc -->
  <circle cx="512" cy="296" r="{CAP_RADIUS:.0f}" fill="#34D399"/>
  <circle cx="296" cy="512" r="{CAP_RADIUS:.0f}" fill="#F9623E"/>

  <!-- 270-degree clockwise gauge sweep from 12 o'clock to 9 o'clock -->
  <g fill="none" stroke-width="{STROKE:.0f}" stroke-linecap="butt">
{chr(10).join(arc_lines)}
  </g>

  <!-- White leading indicator dot at 9 o'clock -->
  <circle cx="296" cy="512" r="{DOT_RADIUS:.0f}" fill="#FFFFFF"/>
</svg>
'''

with open(out_path, "w", encoding="utf-8") as fh:
    fh.write(svg)
PYEOF

# 2. Render PNG sizes from Resources/AppIcon.icns (macOS) or cupo.svg (Linux/--from-svg).
TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

render_png_from_svg() {
  local size="$1"
  local dest="$2"
  if command -v rsvg-convert >/dev/null 2>&1; then
    rsvg-convert -w "$size" -h "$size" "$ICONS_DIR/cupo.svg" -o "$dest"
  elif command -v magick >/dev/null 2>&1; then
    magick -background none -density 384 "$ICONS_DIR/cupo.svg" -resize "${size}x${size}" "PNG32:$dest"
  else
    printf 'error: need rsvg-convert or ImageMagick (magick) to rasterize SVG\n' >&2
    exit 1
  fi
}

resize_png() {
  local src="$1"
  local size="$2"
  local dest="$3"
  if command -v magick >/dev/null 2>&1; then
    magick "$src" -filter Lanczos -resize "${size}x${size}" "PNG32:$dest"
  elif command -v sips >/dev/null 2>&1; then
    sips -z "$size" "$size" "$src" --out "$dest" >/dev/null
  else
    render_png_from_svg "$size" "$dest"
  fi
}

if [[ "$FROM_SVG" -eq 0 && -f "$ICNS_PATH" ]] && command -v iconutil >/dev/null 2>&1; then
  iconutil -c iconset "$ICNS_PATH" -o "$TMP_DIR/AppIcon.iconset"
  cp "$TMP_DIR/AppIcon.iconset/icon_16x16.png"      "$ICONS_DIR/16x16.png"
  cp "$TMP_DIR/AppIcon.iconset/icon_32x32.png"      "$ICONS_DIR/32x32.png"
  cp "$TMP_DIR/AppIcon.iconset/icon_32x32@2x.png"   "$ICONS_DIR/64x64.png"
  cp "$TMP_DIR/AppIcon.iconset/icon_128x128.png"    "$ICONS_DIR/128x128.png"
  cp "$TMP_DIR/AppIcon.iconset/icon_128x128@2x.png" "$ICONS_DIR/128x128@2x.png"
  cp "$TMP_DIR/AppIcon.iconset/icon_256x256.png"    "$ICONS_DIR/256x256.png"
  cp "$TMP_DIR/AppIcon.iconset/icon_512x512.png"    "$ICONS_DIR/512x512.png"
  cp "$TMP_DIR/AppIcon.iconset/icon_512x512.png"    "$ICONS_DIR/icon.png"
  # Generate intermediate sizes needed for Windows .ico and Linux hicolor 48x48
  resize_png "$ICONS_DIR/32x32.png"  24 "$ICONS_DIR/24x24.png"
  resize_png "$ICONS_DIR/512x512.png" 48 "$ICONS_DIR/48x48.png"
else
  for sz in 16 24 32 48 64 128 256 512; do
    render_png_from_svg "$sz" "$ICONS_DIR/${sz}x${sz}.png"
  done
  cp "$ICONS_DIR/256x256.png" "$ICONS_DIR/128x128@2x.png"
  cp "$ICONS_DIR/512x512.png" "$ICONS_DIR/icon.png"
fi

# 3. Pack multi-resolution Windows icon.ico (16, 24, 32, 48, 64, 128, 256 px).
#    Uses PNG-in-ICO frames (supported since Windows Vista, crisp 32-bit RGBA
#    transparency across Windows 10/11 DPI scales and Tauri v2 bundling).
python3 - "$ICONS_DIR" <<'PYEOF'
import os
import struct
import sys

icons_dir = sys.argv[1]
sizes = [16, 24, 32, 48, 64, 128, 256]
frames = []
for sz in sizes:
    path = os.path.join(icons_dir, f"{sz}x{sz}.png")
    with open(path, "rb") as fh:
        data = fh.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"error: {path} is not a valid PNG")
    frames.append((sz, data))

header = struct.pack("<HHH", 0, 1, len(frames))
offset = 6 + 16 * len(frames)
entries = bytearray()
payload = bytearray()

for sz, data in frames:
    dim = 0 if sz >= 256 else sz
    entries += struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(data), offset)
    payload += data
    offset += len(data)

ico_path = os.path.join(icons_dir, "icon.ico")
with open(ico_path, "wb") as fh:
    fh.write(header + entries + payload)
PYEOF

printf 'Generated Cupo cross-platform icons in %s\n' "$ICONS_DIR"
