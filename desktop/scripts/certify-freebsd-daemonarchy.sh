#!/bin/sh
# Automated FreeBSD & Daemonarchy (Hyprland + Waybar) Certification Suite
#
# Strict POSIX /bin/sh (zero bashisms, runs identically on FreeBSD base /bin/sh,
# dash, and macOS /bin/sh).
#
# Verifies all 9 FreeBSD & Daemonarchy certification gates:
#   Gate 1: POSIX /bin/sh syntax (sh -n), shellcheck -s sh (0 warnings), no /bin/bash, no systemctl
#   Gate 2: FreeBSD Port (sysutils/cupo: Makefile, pkg-descr, pkg-plist) structure & consistency
#   Gate 3: Daemonarchy Hyprland rules (windowrulev2, windowrule, exec-once, bindings)
#   Gate 4: Daemonarchy Waybar JSONC module & dynamic theme CSS validation
#   Gate 5: FreeBSD XDG Desktop Entry spec (net.fnxlabs.cupo.desktop -> /usr/local/bin/cupo)
#   Gate 6: Cross-platform App Icon suite completeness for FreeBSD hicolor install
#   Gate 7: Rust workspace FreeBSD & Daemonarchy parity (cfg gates, /usr/local/bin, zero systemctl)
#   Gate 8: Zero-secrets & personal-path hygiene scan across FreeBSD packaging
#   Gate 9: Live cupo-probe contract (--demo --waybar, --demo --json, --hyprland-check)
#
# Usage:
#   desktop/scripts/certify-freebsd-daemonarchy.sh [--require-probe]

set -eu

SCRIPT_DIR="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH='' cd -- "${SCRIPT_DIR}/../.." && pwd)"
FREEBSD_DIR="${REPO_ROOT}/desktop/packaging/freebsd"
PORT_DIR="${FREEBSD_DIR}/port"
DAEMONARCHY_DIR="${FREEBSD_DIR}/daemonarchy"
ICONS_DIR="${REPO_ROOT}/desktop/packaging/icons"

REQUIRE_PROBE=0

for arg in "$@"; do
  case "$arg" in
    --require-probe)
      REQUIRE_PROBE=1
      ;;
    -h|--help)
      sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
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
# Gate 1: Strict POSIX /bin/sh Syntax, ShellCheck (-s sh), Zero bash/systemctl
# ==============================================================================
section "Gate 1: POSIX /bin/sh Syntax, ShellCheck (-s sh), Zero bashisms & systemctl"

for script in \
  "${FREEBSD_DIR}/install-freebsd.sh" \
  "${DAEMONARCHY_DIR}/cupo-wayland-freebsd.sh" \
  "${REPO_ROOT}/desktop/scripts/certify-freebsd-daemonarchy.sh"
do
  rel="${script#"${REPO_ROOT}/"}"
  if [ ! -f "$script" ]; then
    fail "Missing script: $rel"
    continue
  fi

  first_line="$(head -n 1 "$script")"
  if [ "$first_line" = "#!/bin/sh" ]; then
    pass "POSIX shebang (#!/bin/sh): $rel"
  else
    fail "Expected #!/bin/sh shebang in $rel, got: $first_line"
  fi

  if sh -n "$script"; then
    pass "sh -n: $rel"
  else
    fail "sh -n failed: $rel"
  fi

  if command -v shellcheck >/dev/null 2>&1; then
    if shellcheck -s sh -S warning "$script"; then
      pass "shellcheck -s sh -S warning (0 warnings): $rel"
    else
      fail "shellcheck -s sh reported warnings/errors: $rel"
    fi
  else
    skip "shellcheck not installed (skipping static lint for $rel)"
  fi

  if [ "$script" != "${REPO_ROOT}/desktop/scripts/certify-freebsd-daemonarchy.sh" ]; then
    if grep -qE '/bin/bash|systemctl' "$script"; then
      fail "Found forbidden /bin/bash or systemctl reference in $rel"
    else
      pass "Zero /bin/bash and zero systemctl references: $rel"
    fi
  fi
done

# Functional smoke test of POSIX Wayland launcher
FB_WAYLAND_DEFAULT="$(env -i PATH="$PATH" HOME="$HOME" HYPRLAND_INSTANCE_SIGNATURE=test-hypr WAYLAND_DISPLAY=wayland-1 \
  sh "${DAEMONARCHY_DIR}/cupo-wayland-freebsd.sh" --print-wayland-env)"
FB_WAYLAND_DMABUF="$(env -i PATH="$PATH" HOME="$HOME" HYPRLAND_INSTANCE_SIGNATURE=test-hypr WAYLAND_DISPLAY=wayland-1 CUPO_WEBKIT_DMABUF=1 \
  sh "${DAEMONARCHY_DIR}/cupo-wayland-freebsd.sh" --print-wayland-env)"

if printf '%s\n' "$FB_WAYLAND_DEFAULT" | grep -q '^GDK_BACKEND=wayland$' && \
   printf '%s\n' "$FB_WAYLAND_DEFAULT" | grep -q '^WEBKIT_DISABLE_DMABUF_RENDERER=1$' && \
   printf '%s\n' "$FB_WAYLAND_DMABUF" | grep -q '^WEBKIT_DISABLE_DMABUF_RENDERER=$'; then
  pass "cupo-wayland-freebsd.sh Hyprland Wayland & CUPO_WEBKIT_DMABUF override verified"
else
  fail "cupo-wayland-freebsd.sh environment detection smoke test failed"
fi

# ==============================================================================
# Gate 2: FreeBSD Port (sysutils/cupo) Validation
# ==============================================================================
section "Gate 2: FreeBSD Port (sysutils/cupo: Makefile, pkg-descr, pkg-plist)"

if python3 - "$PORT_DIR" <<'PYEOF'
import os
import re
import sys

port_dir = sys.argv[1]
makefile_path = os.path.join(port_dir, "Makefile")
descr_path = os.path.join(port_dir, "pkg-descr")
plist_path = os.path.join(port_dir, "pkg-plist")

for p in (makefile_path, descr_path, plist_path):
    assert os.path.isfile(p), f"Missing FreeBSD port file: {p}"

with open(makefile_path, "r", encoding="utf-8") as fh:
    mk = fh.read()

required_patterns = [
    r"^PORTNAME=\s*cupo$",
    r"^CATEGORIES=\s*sysutils$",
    r"^LICENSE=\s*MIT$",
    r"^USES=.*\bcargo\b",
    r"^USE_GITHUB=\s*yes$",
    r"^GH_ACCOUNT=\s*dgcosenza$",
    r"^GH_PROJECT=\s*cupo$",
    r"^OPTIONS_DEFINE=.*\bGUI\b.*\bHYPRLAND\b.*\bWAYBAR\b",
    r"gtk3",
    r"webkit2-gtk@41",
    r"libayatana-appindicator",
    r"GUI_CARGO_BUILD_ARGS_OFF=.*cupo-probe",
    r"^\.include <bsd\.port\.mk>$",
]
for pat in required_patterns:
    assert re.search(pat, mk, re.M), f"FreeBSD Port Makefile missing pattern: {pat}"

with open(descr_path, "r", encoding="utf-8") as fh:
    descr_lines = [ln.rstrip("\n") for ln in fh]
assert 2 <= len(descr_lines) <= 24, f"pkg-descr line count out of range: {len(descr_lines)}"
assert all(len(ln) <= 80 for ln in descr_lines), "pkg-descr has line exceeding 80 columns"
assert not any(ln.startswith("WWW:") for ln in descr_lines), "WWW belongs in Makefile, not pkg-descr"

with open(plist_path, "r", encoding="utf-8") as fh:
    plist = [ln.strip() for ln in fh if ln.strip()]

for req in (
    "bin/cupo-probe",
    "%%GUI%%bin/cupo",
    "%%GUI%%libexec/cupo/cupo-bin",
    "%%GUI%%share/applications/net.fnxlabs.cupo.desktop",
    "%%HYPRLAND%%%%DATADIR%%/daemonarchy/hyprland-cupo.conf",
    "%%WAYBAR%%%%DATADIR%%/daemonarchy/waybar-cupo.jsonc",
    "%%WAYBAR%%%%DATADIR%%/daemonarchy/waybar-cupo.css",
):
    assert req in plist, f"pkg-plist missing required entry: {req}"
PYEOF
then
  pass "FreeBSD Port Makefile, pkg-descr, and pkg-plist validated"
else
  fail "FreeBSD Port validation failed"
fi

# ==============================================================================
# Gate 3: Daemonarchy Hyprland Rules & Autostart
# ==============================================================================
section "Gate 3: Daemonarchy Hyprland Rules (hyprland-cupo.conf)"

if python3 - "${DAEMONARCHY_DIR}/hyprland-cupo.conf" <<'PYEOF'
import re
import sys

with open(sys.argv[1], "r", encoding="utf-8") as fh:
    conf = fh.read()

required_patterns = [
    r"^exec-once\s*=\s*/usr/local/bin/cupo --tray$",
    r"windowrulev2\s*=\s*minsize 920 620,\s*class:\^\(net\\\.fnxlabs\\\.cupo\)\$",
    r"windowrulev2\s*=\s*float,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*pin,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*stayfocused,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*size 360 540,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*move 100%-376 48,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"windowrulev2\s*=\s*rounding 12,\s*class:\^\(net\\\.fnxlabs\\\.cupo-popover\)\$",
    r"title:\^\(Cupo Popover\)\$",
    r"windowrule\s*\{",
    r"SUPER SHIFT,\s*U,.*\/usr\/local\/bin\/cupo --toggle-popover",
    r"SUPER ALT,\s*U,.*\/usr\/local\/bin\/cupo",
]
for pat in required_patterns:
    assert re.search(pat, conf, re.M), f"Missing expected Daemonarchy Hyprland rule: {pat}"
PYEOF
then
  pass "Daemonarchy Hyprland rules, exec-once, popover geometry, and keybindings verified"
else
  fail "Daemonarchy Hyprland configuration validation failed"
fi

# ==============================================================================
# Gate 4: Daemonarchy Waybar JSONC & CSS
# ==============================================================================
section "Gate 4: Daemonarchy Waybar JSONC Module & Theme CSS"

if python3 - "${DAEMONARCHY_DIR}/waybar-cupo.jsonc" "${DAEMONARCHY_DIR}/waybar-cupo.css" <<'PYEOF'
import json
import re
import sys

jsonc_path, css_path = sys.argv[1:3]

with open(jsonc_path, "r", encoding="utf-8") as fh:
    raw = fh.read()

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
assert "cupo-probe --waybar" in mod.get("exec", ""), "exec must invoke cupo-probe --waybar"
assert mod.get("return-type") == "json", "return-type must be json"
assert mod.get("interval") == 60, "interval must be 60"
assert mod.get("signal") == 12, "signal must be 12"
assert "/usr/local/bin/cupo --toggle-popover" in mod.get("on-click", ""), "on-click must toggle popover"
assert "/usr/local/bin/cupo" in mod.get("on-click-middle", ""), "on-click-middle must open Cupo"

with open(css_path, "r", encoding="utf-8") as fh:
    css = fh.read()

css_no_comments = re.sub(r"/\*.*?\*/", "", css, flags=re.S)
assert css_no_comments.count("{") == css_no_comments.count("}"), "Unbalanced CSS braces"
assert "#custom-cupo" in css_no_comments, "Missing #custom-cupo selector"
assert "@define-color" in css_no_comments, "Missing @define-color definitions"
for cls in (".cupo-normal", ".cupo-elevated", ".cupo-warning", ".cupo-critical", ".cupo-offline"):
    assert cls in css_no_comments, f"Missing required Waybar CSS class {cls}"
PYEOF
then
  pass "Daemonarchy Waybar JSONC module & CSS stylesheet passed strict validation"
else
  fail "Daemonarchy Waybar JSONC / CSS validation failed"
fi

# ==============================================================================
# Gate 5: FreeBSD XDG Desktop Entry Validation
# ==============================================================================
section "Gate 5: FreeBSD XDG Desktop Entry (net.fnxlabs.cupo.desktop)"

DESKTOP_FILE="${DAEMONARCHY_DIR}/net.fnxlabs.cupo.desktop"
if [ ! -f "$DESKTOP_FILE" ]; then
  fail "Missing ${DESKTOP_FILE}"
else
  if command -v desktop-file-validate >/dev/null 2>&1; then
    if desktop-file-validate "$DESKTOP_FILE"; then
      pass "desktop-file-validate passed"
    else
      fail "desktop-file-validate failed"
    fi
  else
    skip "desktop-file-validate not installed (falling back to spec parser)"
  fi

  if python3 - "$DESKTOP_FILE" <<'PYEOF'
import configparser
import sys

cp = configparser.ConfigParser(interpolation=None)
cp.optionxform = str
with open(sys.argv[1], "r", encoding="utf-8") as fh:
    cp.read_file(fh)

assert cp.has_section("Desktop Entry"), "Missing [Desktop Entry]"
de = cp["Desktop Entry"]
assert de.get("Type") == "Application", "Type must be Application"
assert de.get("Name") == "Cupo", "Name must be Cupo"
assert de.get("Exec", "").startswith("/usr/local/bin/cupo"), "Exec must target /usr/local/bin/cupo"
assert de.get("TryExec") == "/usr/local/bin/cupo", "TryExec must be /usr/local/bin/cupo"
assert de.get("Icon") == "net.fnxlabs.cupo", "Icon must be net.fnxlabs.cupo"
assert de.get("StartupWMClass") == "net.fnxlabs.cupo", "StartupWMClass must be net.fnxlabs.cupo"
assert de.get("Terminal") == "false", "Terminal must be false"

for list_key in ("Categories", "Keywords", "Actions"):
    val = de.get(list_key, "")
    assert val.endswith(";"), f"{list_key} must end with trailing semicolon"

cats = [c for c in de["Categories"].split(";") if c]
for req_cat in ("System", "Monitor"):
    assert req_cat in cats, f"Missing required category {req_cat}"

actions = [a for a in de["Actions"].split(";") if a]
assert "open-overview" in actions and "toggle-popover" in actions, "Missing required actions"
for act in actions:
    sec = f"Desktop Action {act}"
    assert cp.has_section(sec), f"Missing [{sec}]"
    assert cp[sec].get("Exec", "").startswith("/usr/local/bin/cupo"), f"Action {act} must invoke /usr/local/bin/cupo"
PYEOF
  then
    pass "FreeBSD XDG Desktop Entry spec validated (/usr/local/bin/cupo, Categories, Actions)"
  else
    fail "FreeBSD XDG Desktop Entry spec validation failed"
  fi
fi

# ==============================================================================
# Gate 6: App Icon Suite Completeness
# ==============================================================================
section "Gate 6: App Icon Suite for FreeBSD Hicolor Theme"

if python3 - "$ICONS_DIR" <<'PYEOF'
import os
import sys

icons_dir = sys.argv[1]
required = [
    "16x16.png", "24x24.png", "32x32.png", "48x48.png",
    "64x64.png", "128x128.png", "256x256.png", "512x512.png",
    "cupo.svg", "cupo-symbolic.svg",
]
for fname in required:
    p = os.path.join(icons_dir, fname)
    assert os.path.isfile(p) and os.path.getsize(p) > 100, f"Missing icon asset: {fname}"
PYEOF
then
  pass "All 10 FreeBSD hicolor PNG + SVG icon assets present"
else
  fail "FreeBSD icon asset check failed"
fi

# ==============================================================================
# Gate 7: Rust Workspace FreeBSD & Daemonarchy Parity
# ==============================================================================
section "Gate 7: Rust Workspace FreeBSD & Daemonarchy Parity"

if python3 - "${REPO_ROOT}/desktop" <<'PYEOF'
import os
import sys

desktop = sys.argv[1]

def read(rel):
    with open(os.path.join(desktop, rel), "r", encoding="utf-8") as fh:
        return fh.read()

# 1. Cargo.toml keyring cfg includes freebsd
prov_cargo = read("crates/cupo-providers/Cargo.toml")
assert 'target_os = "freebsd"' in prov_cargo, "cupo-providers/Cargo.toml must enable keyring on freebsd"

# 2. env.rs SecretStore includes freebsd and /usr/local/bin lookup
env_rs = read("crates/cupo-providers/src/env.rs")
assert 'target_os = "freebsd"' in env_rs, "env.rs must enable SecretStore on freebsd"
assert "/usr/local/bin" in env_rs, "env.rs must include /usr/local/bin in tool search path"

# 3. manual.rs Gemini desktop detection includes /usr/local/share/applications
manual_rs = read("crates/cupo-providers/src/builtin/manual.rs")
assert "/usr/local/share/applications/gemini.desktop" in manual_rs, \
    "manual.rs must check /usr/local/share/applications/gemini.desktop for FreeBSD"

# 4. autostart.rs supports freebsd via XDG autostart without invoking systemctl
autostart_rs = read("src-tauri/src/autostart.rs")
assert 'target_os = "freebsd"' in autostart_rs, "autostart.rs must support freebsd"
assert 'Command::new("systemctl")' not in autostart_rs, "autostart.rs must never invoke systemctl"

# 5. theme_watch.rs & omarchy.rs support Daemonarchy on FreeBSD
theme_watch_rs = read("src-tauri/src/theme_watch.rs")
assert 'target_os = "freebsd"' in theme_watch_rs, "theme_watch.rs must enable watcher on freebsd"
omarchy_rs = read("crates/cupo-core/src/omarchy.rs")
assert "daemonarchy" in omarchy_rs, "omarchy.rs must resolve ~/.config/daemonarchy/current/theme"

# 6. hyprland.rs & state.rs recognize FreeBSD
hyprland_rs = read("crates/cupo-cli/src/hyprland.rs")
assert '"freebsd"' in hyprland_rs, "hyprland.rs must recognize freebsd"
state_rs = read("src-tauri/src/state.rs")
assert '"freebsd"' in state_rs and "Daemonarchy" in state_rs, "state.rs must recognize FreeBSD / Daemonarchy"

# 7. Ensure zero Command::new("systemctl") calls anywhere in Rust desktop workspace
for root_dir, dirs, files in os.walk(desktop):
    dirs[:] = [d for d in dirs if d not in ("target", "node_modules", "dist")]
    for fn in files:
        if fn.endswith(".rs"):
            p = os.path.join(root_dir, fn)
            with open(p, "r", encoding="utf-8", errors="ignore") as fh:
                content = fh.read()
            assert 'Command::new("systemctl")' not in content, f"Forbidden systemctl call in {p}"
PYEOF
then
  pass "Rust workspace FreeBSD cfg gates, /usr/local/bin lookup, Daemonarchy theme watch, and zero systemctl verified"
else
  fail "Rust workspace FreeBSD parity check failed"
fi

# ==============================================================================
# Gate 8: Zero-Secrets & Hygiene Scan
# ==============================================================================
section "Gate 8: Zero-Secrets & Hygiene Scan"

if python3 - "$REPO_ROOT" <<'PYEOF'
import os
import re
import sys

root = sys.argv[1]
targets = [
    os.path.join(root, "desktop/packaging/freebsd"),
    os.path.join(root, "desktop/scripts/certify-freebsd-daemonarchy.sh"),
]

patterns = [
    (re.compile("sk-" + "[A-Za-z0-9_-]{20,}"), "OpenAI/Anthropic-like secret key"),
    (re.compile("ghp_" + "[A-Za-z0-9]{20,}"), "GitHub personal access token"),
    (re.compile("AK" + "IA[0-9A-Z]{16}"), "AWS access key"),
    (re.compile("AI" + "za[0-9A-Za-z_-]{30,}"), "Google API key"),
    (re.compile("/Us" + "ers/[A-Za-z0-9._-]+/"), "Hardcoded macOS personal home path"),
]

issues = []

def scan_file(path):
    with open(path, "r", encoding="utf-8", errors="ignore") as fh:
        for lineno, line in enumerate(fh, 1):
            for rx, label in patterns:
                if rx.search(line):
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
  pass "Zero secrets, tokens, or personal home paths found across FreeBSD packaging"
else
  fail "Secrets / hygiene scan found violations"
fi

# ==============================================================================
# Gate 9: Live cupo-probe Contract Verification (when binary is available)
# ==============================================================================
section "Gate 9: Live cupo-probe Contract Verification"

PROBE_BIN="${CUPO_PROBE_BIN:-}"
if [ -z "$PROBE_BIN" ]; then
  for cand in \
    "${REPO_ROOT}/desktop/target/release/cupo-probe" \
    "${REPO_ROOT}/desktop/target/debug/cupo-probe" \
    "$(command -v cupo-probe 2>/dev/null || true)"
  do
    if [ -n "$cand" ] && [ -x "$cand" ]; then
      PROBE_BIN="$cand"
      break
    fi
  done
fi

if [ -n "$PROBE_BIN" ] && [ -x "$PROBE_BIN" ]; then
  if WAYBAR_OUT="$("$PROBE_BIN" --demo --waybar)" && python3 - "$WAYBAR_OUT" <<'PYEOF'
import json
import sys

obj = json.loads(sys.argv[1])
for key in ("text", "tooltip", "class", "percentage"):
    assert key in obj, f"Missing Waybar JSON key: {key}"
assert isinstance(obj["text"], str) and obj["text"].strip(), "text must be non-empty"
assert isinstance(obj["tooltip"], str) and obj["tooltip"].strip(), "tooltip must be non-empty"
assert isinstance(obj["percentage"], (int, float)) and 0 <= obj["percentage"] <= 100
PYEOF
  then
    pass "cupo-probe --demo --waybar JSON contract verified"
  else
    fail "cupo-probe --demo --waybar contract failed"
  fi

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

  if HYPR_OUT="$("$PROBE_BIN" --hyprland-check --json)" && python3 - "$HYPR_OUT" <<'PYEOF'
import json
import sys

obj = json.loads(sys.argv[1])
assert isinstance(obj, dict) and len(obj) > 0, "Expected non-empty JSON object"
PYEOF
  then
    pass "cupo-probe --hyprland-check --json contract verified"
  else
    fail "cupo-probe --hyprland-check --json verification failed"
  fi
else
  if [ "$REQUIRE_PROBE" -eq 1 ]; then
    fail "cupo-probe binary not found (--require-probe set)"
  else
    skip "cupo-probe binary not built yet (set CUPO_PROBE_BIN or build desktop workspace to run Gate 9)"
  fi
fi

# ==============================================================================
# Certification Summary
# ==============================================================================
printf '\n==========================================================\n'
printf 'Cupo FreeBSD & Daemonarchy Certification Summary:\n'
printf '  PASS: %d   SKIP: %d   FAIL: %d\n' "$PASS_COUNT" "$SKIP_COUNT" "$FAIL_COUNT"
printf '==========================================================\n'

if [ "$FAIL_COUNT" -ne 0 ]; then
  exit 1
fi
exit 0
