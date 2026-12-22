#!/usr/bin/env bash
# Automated Hyprland (Omarchy & CachyOS) + Windows 11 Packaging Certification Suite
#
# Verifies all 10 Cupo desktop packaging & Hyprland certification gates:
#   Gate 1:  Shell script syntax (bash -n) & shellcheck -S warning (0 warnings)
#   Gate 2:  XDG Desktop Entry spec (net.fnxlabs.cupo.desktop)
#   Gate 3:  Hardened systemd --user unit (cupo.service)
#   Gate 4:  Hyprland & Omarchy window rules, autostart, and bindd cheatsheet syntax
#   Gate 5:  Omarchy Waybar JSONC module & dynamic theme CSS validation
#   Gate 6:  Arch / CachyOS / Omarchy PKGBUILD & .SRCINFO consistency
#   Gate 7:  Cross-platform App Icon suite completeness & magic/dimension checks
#   Gate 8:  Windows 11 manifest (PerMonitorV2) & PowerShell installer checks
#   Gate 9:  Zero-secrets & personal-path hygiene scan across packaging & docs
#   Gate 10: Live cupo-probe contract (--demo --waybar, --demo --json, --hyprland-check)
#
# Usage:
#   desktop/scripts/certify-hyprland.sh [--require-probe] [--with-docker]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
LINUX_DIR="$REPO_ROOT/desktop/packaging/linux"
WINDOWS_DIR="$REPO_ROOT/desktop/packaging/windows"
ICONS_DIR="$REPO_ROOT/desktop/packaging/icons"

REQUIRE_PROBE=0
WITH_DOCKER=0

for arg in "$@"; do
  case "$arg" in
    --require-probe)
      REQUIRE_PROBE=1
      ;;
    --with-docker)
      WITH_DOCKER=1
      ;;
    -h|--help)
      sed -n '2,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      printf 'error: unknown option: %s\n' "$arg" >&2
      exit 2
      ;;
  esac
done

PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '[PASS] %s\n' "$*"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf '[FAIL] %s\n' "$*" >&2
}

skip() {
  SKIP_COUNT=$((SKIP_COUNT + 1))
  printf '[SKIP] %s\n' "$*"
}

section() {
  printf '\n=== %s ===\n' "$*"
}

# ==============================================================================
# Gate 1: Shell Script Syntax & ShellCheck (0 warnings)
# ==============================================================================
section "Gate 1: Shell Script Syntax (bash -n) & ShellCheck (-S warning)"

SHELL_SCRIPTS=(
  "$LINUX_DIR/launcher/cupo-wayland.sh"
  "$LINUX_DIR/install-hyprland.sh"
  "$REPO_ROOT/desktop/scripts/certify-hyprland.sh"
  "$REPO_ROOT/desktop/scripts/generate-icons.sh"
)

for script in "${SHELL_SCRIPTS[@]}"; do
  rel="${script#"$REPO_ROOT"/}"
  if [[ ! -f "$script" ]]; then
    fail "Missing script: $rel"
    continue
  fi
  if bash -n "$script"; then
    pass "bash -n: $rel"
  else
    fail "bash -n failed: $rel"
  fi
  if command -v shellcheck >/dev/null 2>&1; then
    if shellcheck -S warning "$script"; then
      pass "shellcheck -S warning (0 warnings): $rel"
    else
      fail "shellcheck reported warnings/errors: $rel"
    fi
  else
    skip "shellcheck not installed (skipping static lint for $rel)"
  fi
done

# Functional smoke test of cupo-wayland.sh Wayland/Hyprland env decision logic
WAYLAND_ENV_DEFAULT="$(env -i PATH="$PATH" HOME="$HOME" HYPRLAND_INSTANCE_SIGNATURE=test-hypr WAYLAND_DISPLAY=wayland-1 \
  bash "$LINUX_DIR/launcher/cupo-wayland.sh" --print-wayland-env)"
WAYLAND_ENV_DMABUF="$(env -i PATH="$PATH" HOME="$HOME" HYPRLAND_INSTANCE_SIGNATURE=test-hypr WAYLAND_DISPLAY=wayland-1 CUPO_WEBKIT_DMABUF=1 \
  bash "$LINUX_DIR/launcher/cupo-wayland.sh" --print-wayland-env)"

if grep -q '^GDK_BACKEND=wayland$' <<< "$WAYLAND_ENV_DEFAULT" && \
   grep -q '^WEBKIT_DISABLE_DMABUF_RENDERER=1$' <<< "$WAYLAND_ENV_DEFAULT" && \
   grep -q '^WEBKIT_DISABLE_DMABUF_RENDERER=$' <<< "$WAYLAND_ENV_DMABUF"; then
  pass "cupo-wayland.sh Hyprland Wayland & CUPO_WEBKIT_DMABUF override behavior verified"
else
  fail "cupo-wayland.sh environment detection smoke test failed"
fi

# ==============================================================================
# Gate 2: XDG Desktop Entry Validation
# ==============================================================================
section "Gate 2: XDG Desktop Entry (net.fnxlabs.cupo.desktop)"

DESKTOP_FILE="$LINUX_DIR/xdg/net.fnxlabs.cupo.desktop"
if [[ ! -f "$DESKTOP_FILE" ]]; then
  fail "Missing $DESKTOP_FILE"
else
  if command -v desktop-file-validate >/dev/null 2>&1; then
    if desktop-file-validate "$DESKTOP_FILE"; then
      pass "desktop-file-validate passed"
    else
      fail "desktop-file-validate failed"
    fi
  fi

  if python3 - "$DESKTOP_FILE" <<'PYEOF'
import configparser
import sys

path = sys.argv[1]
cp = configparser.ConfigParser(interpolation=None)
cp.optionxform = str
with open(path, "r", encoding="utf-8") as fh:
    cp.read_file(fh)

assert cp.has_section("Desktop Entry"), "Missing [Desktop Entry]"
de = cp["Desktop Entry"]
assert de.get("Type") == "Application", "Type must be Application"
assert de.get("Name") == "Cupo", "Name must be Cupo"
assert "cupo" in de.get("Exec", ""), "Exec must invoke cupo"
assert de.get("Icon") == "net.fnxlabs.cupo", "Icon must be net.fnxlabs.cupo"
assert de.get("StartupWMClass") == "net.fnxlabs.cupo", "StartupWMClass must be net.fnxlabs.cupo"
assert de.get("Terminal") == "false", "Terminal must be false"

for list_key in ("Categories", "Keywords", "Actions"):
    val = de.get(list_key, "")
    assert val.endswith(";"), f"{list_key} must end with trailing semicolon"

cats = [c for c in de["Categories"].split(";") if c]
for req_cat in ("Utility", "Development", "Monitor"):
    assert req_cat in cats, f"Missing required category {req_cat}"

actions = [a for a in de["Actions"].split(";") if a]
assert "open-overview" in actions and "toggle-popover" in actions, "Missing open-overview / toggle-popover actions"
for act in actions:
    sec = f"Desktop Action {act}"
    assert cp.has_section(sec), f"Missing [{sec}]"
    assert cp[sec].get("Name"), f"Missing Name in [{sec}]"
    assert cp[sec].get("Exec"), f"Missing Exec in [{sec}]"
PYEOF
  then
    pass "XDG Desktop Entry spec check passed (StartupWMClass, Categories, Actions)"
  else
    fail "XDG Desktop Entry spec validation failed"
  fi
fi

# ==============================================================================
# Gate 3: systemd --user Unit Validation
# ==============================================================================
section "Gate 3: systemd --user Service (cupo.service)"

SERVICE_FILE="$LINUX_DIR/systemd/cupo.service"
if [[ ! -f "$SERVICE_FILE" ]]; then
  fail "Missing $SERVICE_FILE"
else
  if python3 - "$SERVICE_FILE" <<'PYEOF'
import sys

path = sys.argv[1]
sections = {}
current = None
with open(path, "r", encoding="utf-8") as fh:
    for raw in fh:
        line = raw.strip()
        if not line or line.startswith("#") or line.startswith(";"):
            continue
        if line.startswith("[") and line.endswith("]"):
            current = line[1:-1]
            sections.setdefault(current, [])
            continue
        assert current is not None, f"Directive outside section: {line}"
        assert "=" in line, f"Invalid directive: {line}"
        k, v = line.split("=", 1)
        sections[current].append((k.strip(), v.strip()))

for req in ("Unit", "Service", "Install"):
    assert req in sections, f"Missing [{req}]"

unit_map = {}
for k, v in sections["Unit"]:
    unit_map.setdefault(k, []).append(v)
svc_map = dict(sections["Service"])
inst_map = dict(sections["Install"])

assert any("graphical-session.target" in v for v in unit_map.get("PartOf", [])), "PartOf must include graphical-session.target"
assert any("hyprland-session.target" in v for v in unit_map.get("After", [])), "After must include hyprland-session.target"
assert svc_map.get("ExecStart", "").startswith("/usr/bin/cupo"), "ExecStart must invoke /usr/bin/cupo"
assert svc_map.get("Restart") == "on-failure", "Restart must be on-failure"
assert svc_map.get("RestartSec") == "5", "RestartSec must be 5"
assert svc_map.get("NoNewPrivileges") == "yes", "NoNewPrivileges must be yes"
assert svc_map.get("PrivateTmp") == "yes", "PrivateTmp must be yes"
assert inst_map.get("WantedBy") == "graphical-session.target", "WantedBy must be graphical-session.target"
PYEOF
  then
    pass "cupo.service unit structure, Hyprland ordering, and hardening verified"
  else
    fail "cupo.service validation failed"
  fi
fi

# ==============================================================================
# Gate 4: Hyprland & Omarchy Rules, Autostart, and Bindings
# ==============================================================================
section "Gate 4: Hyprland & Omarchy Configuration Rules"

if python3 - "$LINUX_DIR/hyprland/cupo.conf" "$LINUX_DIR/omarchy/hypr-autostart.conf" "$LINUX_DIR/omarchy/hypr-bindings.conf" <<'PYEOF'
import re
import sys

cupo_conf, autostart_conf, bindings_conf = sys.argv[1:4]

with open(cupo_conf, "r", encoding="utf-8") as fh:
    conf = fh.read()

required_patterns = [
    r"windowrulev2\s*=\s*minsize 920 620,\s*class:\^\(net\\\.fnxlabs\\\.cupo\)\$",
    r"windowrulev2\s*=\s*float,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*pin,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*stayfocused,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*size 360 540,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*move 100%-376 48,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*rounding 12,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*animation popin 85%,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"title:\^\(Cupo Popover\)\$",
    r"windowrule\s*\{",
    r"SUPER SHIFT,\s*U,.*cupo --toggle-popover",
    r"SUPER ALT,\s*U,.*cupo",
]
for pat in required_patterns:
    assert re.search(pat, conf), f"Missing expected Hyprland rule pattern: {pat}"

with open(autostart_conf, "r", encoding="utf-8") as fh:
    auto = fh.read()
assert re.search(r"^\s*exec-once\s*=\s*cupo --tray\s*$", auto, re.M), "hypr-autostart.conf must contain exec-once = cupo --tray"

with open(bindings_conf, "r", encoding="utf-8") as fh:
    binds = fh.read()
bindd_lines = [ln.strip() for ln in binds.splitlines() if ln.strip().startswith("bindd")]
assert len(bindd_lines) >= 2, "Expected at least 2 Omarchy bindd entries"
for ln in bindd_lines:
    rhs = ln.split("=", 1)[1]
    fields = [f.strip() for f in rhs.split(",")]
    assert len(fields) == 5, f"Omarchy bindd must have 5 comma-separated fields: {ln}"
    assert all(fields), f"Empty field in bindd: {ln}"
assert any("cupo --toggle-popover" in ln and "Cupo AI Quota" in ln for ln in bindd_lines), \
    "Missing Omarchy bindd entry for Cupo AI Quota (--toggle-popover)"
PYEOF
then
  pass "Hyprland window rules (v0.45+/v0.5x + v0.53+ notes), autostart, and Omarchy bindd verified"
else
  fail "Hyprland / Omarchy rule verification failed"
fi

# ==============================================================================
# Gate 5: Omarchy Waybar JSONC & CSS Validation
# ==============================================================================
section "Gate 5: Omarchy Waybar Module JSONC & Theme CSS"

if python3 - "$LINUX_DIR/omarchy/waybar-module.jsonc" "$LINUX_DIR/omarchy/waybar-style.css" <<'PYEOF'
import json
import re
import sys

jsonc_path, css_path = sys.argv[1:3]

with open(jsonc_path, "r", encoding="utf-8") as fh:
    raw = fh.read()

# Strip /* ... */ and // comments safely outside double-quoted strings
def strip_jsonc(text):
    out = []
    i, n = 0, len(text)
    in_str = False
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == '"':
                in_str = False
            i += 1
        else:
            if ch == '"':
                in_str = True
                out.append(ch)
                i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "/":
                while i < n and text[i] != "\n":
                    i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "*":
                i += 2
                while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                    i += 1
                i += 2
            else:
                out.append(ch)
                i += 1
    return "".join(out)

data = json.loads(strip_jsonc(raw))
assert "custom/cupo" in data, 'Missing "custom/cupo" object'
mod = data["custom/cupo"]
assert mod.get("exec") == "cupo-probe --waybar", "exec must be cupo-probe --waybar"
assert mod.get("return-type") == "json", "return-type must be json"
assert mod.get("interval") == 60, "interval must be 60"
assert mod.get("signal") == 12, "signal must be 12 (RTMIN+12)"
assert mod.get("on-click") == "cupo --toggle-popover", "on-click must toggle popover"
assert "RTMIN+12" in mod.get("on-click-right", ""), "on-click-right must signal RTMIN+12"
assert mod.get("on-click-middle") == "cupo", "on-click-middle must open main Cupo window"

with open(css_path, "r", encoding="utf-8") as fh:
    css = fh.read()

css_no_comments = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
assert css_no_comments.count("{") == css_no_comments.count("}"), "Unbalanced CSS braces"
assert css_no_comments.count("{") >= 6, "Expected styling blocks for #custom-cupo states"
assert "#custom-cupo" in css_no_comments, "Missing #custom-cupo selector"
assert "@define-color" in css_no_comments, "Missing @define-color definitions"
for cls in (".cupo-normal", ".cupo-elevated", ".cupo-warning", ".cupo-critical", ".cupo-offline"):
    assert cls in css_no_comments, f"Missing required Waybar CSS class {cls}"
PYEOF
then
  pass "Omarchy Waybar JSONC module & CSS stylesheet passed strict validation"
else
  fail "Omarchy Waybar JSONC / CSS validation failed"
fi

# ==============================================================================
# Gate 6: Arch / CachyOS / Omarchy PKGBUILD & .SRCINFO
# ==============================================================================
section "Gate 6: Arch / CachyOS / Omarchy PKGBUILD & .SRCINFO"

PKGBUILD_PATH="$LINUX_DIR/arch/PKGBUILD"
SRCINFO_PATH="$LINUX_DIR/arch/.SRCINFO"

if bash -n "$PKGBUILD_PATH"; then
  pass "bash -n: desktop/packaging/linux/arch/PKGBUILD"
else
  fail "bash -n failed on PKGBUILD"
fi

if python3 - "$PKGBUILD_PATH" "$SRCINFO_PATH" <<'PYEOF'
import subprocess
import sys

pkgbuild, srcinfo = sys.argv[1:3]

probe_script = f'''
set -euo pipefail
source "{pkgbuild}"
printf 'pkgname=%s\\n' "$pkgname"
printf 'pkgver=%s\\n' "$pkgver"
printf 'pkgrel=%s\\n' "$pkgrel"
printf 'license=%s\\n' "${{license[*]}}"
printf 'arch=%s\\n' "${{arch[*]}}"
printf 'depends=%s\\n' "${{depends[*]}}"
printf 'makedepends=%s\\n' "${{makedepends[*]}}"
printf 'optdepends_count=%d\\n' "${{#optdepends[@]}}"
declare -F build >/dev/null
declare -F package >/dev/null
'''
out = subprocess.check_output(["bash", "-c", probe_script], text=True)
meta = dict(line.split("=", 1) for line in out.strip().splitlines())

assert meta["pkgname"] == "cupo", f"Unexpected pkgname: {meta['pkgname']}"
assert meta["license"] == "MIT", f"Unexpected license: {meta['license']}"
assert "x86_64" in meta["arch"].split(), "arch must include x86_64"

deps = set(meta["depends"].split())
for req_dep in ("webkit2gtk-4.1", "gtk3", "libayatana-appindicator", "sqlite", "libsecret", "hicolor-icon-theme", "xdg-utils"):
    assert req_dep in deps, f"Missing required depends: {req_dep}"

mdeps = set(meta["makedepends"].split())
for req_mdep in ("rust", "cargo", "nodejs", "npm", "pkgconf", "clang"):
    assert req_mdep in mdeps, f"Missing required makedepends: {req_mdep}"

assert int(meta["optdepends_count"]) >= 7, "Expected >= 7 optdepends entries"

with open(pkgbuild, "r", encoding="utf-8") as fh:
    pb_text = fh.read()

# Verify CachyOS flags are never overwritten and all required paths are installed
for forbidden in ("CFLAGS=", "CXXFLAGS=", "RUSTFLAGS="):
    assert forbidden not in pb_text, f"PKGBUILD must not clobber distro {forbidden}"

for req_install in (
    "/usr/lib/cupo/cupo-bin",
    "/usr/bin/cupo",
    "/usr/bin/cupo-probe",
    "/usr/share/applications/net.fnxlabs.cupo.desktop",
    "/usr/lib/systemd/user/cupo.service",
    "/usr/share/cupo/hyprland/cupo.conf",
    "/usr/share/cupo/omarchy/waybar-module.jsonc",
    "/usr/share/licenses/${pkgname}/LICENSE",
):
    assert req_install in pb_text, f"PKGBUILD package() missing install target: {req_install}"

with open(srcinfo, "r", encoding="utf-8") as fh:
    si_text = fh.read()

assert f"pkgbase = {meta['pkgname']}" in si_text, ".SRCINFO pkgbase mismatch"
assert f"pkgver = {meta['pkgver']}" in si_text, ".SRCINFO pkgver mismatch"
assert f"pkgrel = {meta['pkgrel']}" in si_text, ".SRCINFO pkgrel mismatch"
for req_dep in deps:
    assert f"\tdepends = {req_dep}" in si_text, f".SRCINFO missing depends = {req_dep}"
for req_mdep in mdeps:
    assert f"\tmakedepends = {req_mdep}" in si_text, f".SRCINFO missing makedepends = {req_mdep}"
PYEOF
then
  pass "PKGBUILD metadata, dependencies, CachyOS flag preservation, install map, and .SRCINFO sync verified"
else
  fail "PKGBUILD / .SRCINFO verification failed"
fi

if [[ "$WITH_DOCKER" -eq 1 ]]; then
  if command -v docker >/dev/null 2>&1; then
    if docker run --rm -v "$LINUX_DIR/arch:/pkg:ro" archlinux:latest \
      bash -c 'pacman -Sy --noconfirm pacman-contrib >/dev/null 2>&1 && useradd -m builder && runuser -u builder -- bash -c "cd /pkg && makepkg --printsrcinfo" >/dev/null'; then
      pass "Docker Arch Linux makepkg --printsrcinfo verified"
    else
      fail "Docker Arch Linux makepkg check failed"
    fi
  else
    skip "Docker not available for Arch container makepkg check"
  fi
fi

# ==============================================================================
# Gate 7: Cross-Platform App Icon Suite
# ==============================================================================
section "Gate 7: Cross-Platform App Icon Suite"

if python3 - "$ICONS_DIR" <<'PYEOF'
import os
import struct
import sys
import xml.etree.ElementTree as ET

icons_dir = sys.argv[1]

expected_pngs = {
    "16x16.png": (16, 16),
    "24x24.png": (24, 24),
    "32x32.png": (32, 32),
    "48x48.png": (48, 48),
    "64x64.png": (64, 64),
    "128x128.png": (128, 128),
    "128x128@2x.png": (256, 256),
    "256x256.png": (256, 256),
    "512x512.png": (512, 512),
    "icon.png": (512, 512),
}

for fname, (ew, eh) in expected_pngs.items():
    p = os.path.join(icons_dir, fname)
    assert os.path.isfile(p) and os.path.getsize(p) > 100, f"Missing or tiny PNG: {fname}"
    with open(p, "rb") as fh:
        hdr = fh.read(24)
    assert hdr[:8] == b"\x89PNG\r\n\x1a\n", f"Invalid PNG magic: {fname}"
    w, h = struct.unpack(">II", hdr[16:24])
    assert (w, h) == (ew, eh), f"{fname} dimensions {(w, h)} != expected {(ew, eh)}"

for svg_name in ("cupo.svg", "cupo-symbolic.svg"):
    p = os.path.join(icons_dir, svg_name)
    assert os.path.isfile(p) and os.path.getsize(p) > 200, f"Missing or tiny SVG: {svg_name}"
    tree = ET.parse(p)
    root = tree.getroot()
    assert root.tag.endswith("svg"), f"{svg_name} root element is not <svg>"
    assert "viewBox" in root.attrib, f"{svg_name} missing viewBox"

ico_path = os.path.join(icons_dir, "icon.ico")
assert os.path.isfile(ico_path) and os.path.getsize(ico_path) > 1000, "Missing or tiny icon.ico"
with open(ico_path, "rb") as fh:
    ico = fh.read()
reserved, ico_type, count = struct.unpack("<HHH", ico[:6])
assert reserved == 0 and ico_type == 1, "Invalid ICO header"
assert count >= 6, f"Expected >= 6 resolutions in icon.ico, found {count}"
ico_dims = set()
for i in range(count):
    entry = ico[6 + i * 16 : 6 + (i + 1) * 16]
    w, h, _, _, _, _, size, offset = struct.unpack("<BBBBHHII", entry)
    w = 256 if w == 0 else w
    h = 256 if h == 0 else h
    assert offset + size <= len(ico), f"ICO frame {i} truncated"
    ico_dims.add((w, h))
for req_dim in ((16, 16), (32, 32), (48, 48), (256, 256)):
    assert req_dim in ico_dims, f"icon.ico missing resolution {req_dim}"
PYEOF
then
  pass "All 13 icon files validated (PNG dimensions, SVG XML, multi-res Windows icon.ico)"
else
  fail "App icon suite validation failed"
fi

# ==============================================================================
# Gate 8: Windows 11 Packaging & Manifest Validation
# ==============================================================================
section "Gate 8: Windows 11 Manifest & PowerShell Installer"

if python3 - "$WINDOWS_DIR/cupo.manifest" "$WINDOWS_DIR/install-windows.ps1" <<'PYEOF'
import sys
import xml.etree.ElementTree as ET

manifest_path, ps1_path = sys.argv[1:3]

tree = ET.parse(manifest_path)
with open(manifest_path, "r", encoding="utf-8") as fh:
    m_text = fh.read()
assert "PerMonitorV2" in m_text, "cupo.manifest must enable PerMonitorV2 DPI awareness"
assert "{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}" in m_text, "cupo.manifest must declare Windows 10/11 compatibility GUID"
assert 'level="asInvoker"' in m_text, "cupo.manifest must use asInvoker execution level"
assert 'name="net.fnxlabs.cupo"' in m_text, "cupo.manifest assemblyIdentity must match net.fnxlabs.cupo"

with open(ps1_path, "r", encoding="utf-8") as fh:
    ps1 = fh.read()
assert ps1.count("{") == ps1.count("}"), "Unbalanced braces in install-windows.ps1"
assert "{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}" in ps1, "install-windows.ps1 must check official WebView2 Runtime GUID"
assert "Programs\\Cupo" in ps1, "install-windows.ps1 must default to %LOCALAPPDATA%\\Programs\\Cupo"
assert "[switch]$Uninstall" in ps1, "install-windows.ps1 must support -Uninstall"
assert "[switch]$RegisterStartup" in ps1, "install-windows.ps1 must support -RegisterStartup"
assert "Software\\Microsoft\\Windows\\CurrentVersion\\Run" in ps1, "install-windows.ps1 must target HKCU Run startup key"
PYEOF
then
  pass "Windows 11 PerMonitorV2 manifest & PowerShell installer validated"
else
  fail "Windows 11 packaging validation failed"
fi

# ==============================================================================
# Gate 9: Zero-Secrets & Personal Path Hygiene Scan
# ==============================================================================
section "Gate 9: Zero-Secrets & Hygiene Scan"

if python3 - "$REPO_ROOT" <<'PYEOF'
import os
import re
import sys

root = sys.argv[1]
targets = [
    os.path.join(root, "desktop/packaging"),
    os.path.join(root, "desktop/scripts"),
    os.path.join(root, "docs/LINUX-HYPRLAND.md"),
    os.path.join(root, "docs/WINDOWS.md"),
]

patterns = [
    (re.compile(r"sk-[A-Za-z0-9_-]{20,}"), "OpenAI/Anthropic-like secret key"),
    (re.compile(r"ghp_[A-Za-z0-9]{20,}"), "GitHub personal access token"),
    (re.compile(r"AKIA[0-9A-Z]{16}"), "AWS access key"),
    (re.compile(r"AIza[0-9A-Za-z_-]{30,}"), "Google API key"),
    (re.compile(r"/Users/[A-Za-z0-9._-]+/"), "Hardcoded macOS personal home path"),
]

text_exts = {".sh", ".conf", ".jsonc", ".css", ".desktop", ".service", ".md", ".ps1", ".manifest", ".svg", ""}
issues = []

def scan_file(path):
    base = os.path.basename(path)
    _, ext = os.path.splitext(base)
    if ext.lower() not in text_exts and base not in ("PKGBUILD", ".SRCINFO"):
        return
    with open(path, "r", encoding="utf-8", errors="ignore") as fh:
        for lineno, line in enumerate(fh, 1):
            for rx, label in patterns:
                if rx.search(line):
                    # Ignore this scanner's own regex literal lines in certify-hyprland.sh
                    if base == "certify-hyprland.sh" and "re.compile(" in line:
                        continue
                    issues.append(f"{os.path.relpath(path, root)}:{lineno}: {label}")

for t in targets:
    if os.path.isfile(t):
        scan_file(t)
    elif os.path.isdir(t):
        for dirpath, _, filenames in os.walk(t):
            for fn in filenames:
                scan_file(os.path.join(dirpath, fn))

if issues:
    for item in issues:
        print(item, file=sys.stderr)
    raise SystemExit(1)
PYEOF
then
  pass "Zero secrets, tokens, or personal home paths found across packaging & docs"
else
  fail "Secrets / hygiene scan found violations"
fi

# ==============================================================================
# Gate 10: Live cupo-probe Contract Verification (when binary is available)
# ==============================================================================
section "Gate 10: Live cupo-probe Contract Verification"

PROBE_BIN="${CUPO_PROBE_BIN:-}"
if [[ -z "$PROBE_BIN" ]]; then
  for cand in \
    "$REPO_ROOT/desktop/target/release/cupo-probe" \
    "$REPO_ROOT/desktop/target/debug/cupo-probe" \
    "$(command -v cupo-probe 2>/dev/null || true)"; do
    if [[ -n "$cand" && -x "$cand" ]]; then
      PROBE_BIN="$cand"
      break
    fi
  done
fi

if [[ -n "$PROBE_BIN" && -x "$PROBE_BIN" ]]; then
  # 10a: --demo --waybar contract
  if WAYBAR_OUT="$("$PROBE_BIN" --demo --waybar)" && python3 - "$WAYBAR_OUT" <<'PYEOF'
import json
import sys

obj = json.loads(sys.argv[1])
for key in ("text", "tooltip", "class", "percentage"):
    assert key in obj, f"Missing Waybar JSON key: {key}"
assert isinstance(obj["text"], str) and obj["text"].strip(), "text must be non-empty string"
assert isinstance(obj["tooltip"], str) and obj["tooltip"].strip(), "tooltip must be non-empty string"
assert isinstance(obj["percentage"], (int, float)) and 0 <= obj["percentage"] <= 100, "percentage must be 0..100"
PYEOF
  then
    pass "cupo-probe --demo --waybar JSON contract verified"
  else
    fail "cupo-probe --demo --waybar contract failed"
  fi

  # 10b: --demo --json (13 synthetic demo agents)
  if DEMO_OUT="$("$PROBE_BIN" --demo --json)" && python3 - "$DEMO_OUT" <<'PYEOF'
import json
import sys

data = json.loads(sys.argv[1])
agents = data if isinstance(data, list) else data.get("agents", [])
assert len(agents) == 13, f"Expected 13 demo agents, found {len(agents)}"
PYEOF
  then
    pass "cupo-probe --demo --json returned all 13 demo agents"
  else
    fail "cupo-probe --demo --json verification failed"
  fi

  # 10c: --hyprland-check --json
  if HYPR_OUT="$("$PROBE_BIN" --hyprland-check --json)" && python3 - "$HYPR_OUT" <<'PYEOF'
import json
import sys

obj = json.loads(sys.argv[1])
assert isinstance(obj, dict) and len(obj) > 0, "Expected non-empty JSON object from --hyprland-check"
PYEOF
  then
    pass "cupo-probe --hyprland-check --json contract verified"
  else
    fail "cupo-probe --hyprland-check --json verification failed"
  fi
else
  if [[ "$REQUIRE_PROBE" -eq 1 ]]; then
    fail "cupo-probe binary not found (--require-probe set)"
  else
    skip "cupo-probe binary not built yet (set CUPO_PROBE_BIN or build desktop workspace to run Gate 10)"
  fi
fi

# ==============================================================================
# Certification Summary
# ==============================================================================
printf '\n==========================================================\n'
printf 'Cupo Hyprland & Cross-Platform Certification Summary:\n'
printf '  PASS: %d   SKIP: %d   FAIL: %d\n' "$PASS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT"
printf '==========================================================\n'

if [[ "$FAIL_COUNT" -ne 0 ]]; then
  exit 1
fi
exit 0
