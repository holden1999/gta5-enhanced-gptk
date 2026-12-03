#!/usr/bin/env bash
# gta5-enhanced-gptk — one-command setup for GTA V Enhanced (Steam 3240220) on
# Apple Silicon, running under BridgePlay's WineCX with Apple's D3DMetal (GPTK).
#
# Usage:  ./install.sh [--check] [--dry-run]
#         ./install.sh --check     report what is present, change nothing
#         ./install.sh --dry-run   print every write, change nothing
#
# The script is idempotent: every file it replaces is copied once to <file>.gptk-bak
# and skipped afterwards when the content already matches.
set -euo pipefail

APPID=3240220
GAMENAME="Grand Theft Auto V Enhanced"
STEAM_SUPPORT="${STEAM_SUPPORT:-$HOME/Library/Application Support/Steam}"
BP_SUPPORT="${BP_SUPPORT:-$HOME/Library/Application Support/bridgeplay}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIST="$HERE/dist"
MODE=install

for arg in "$@"; do
  case "$arg" in
    --check) MODE=check ;;
    --dry-run) [ "$MODE" = install ] && MODE=dry ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) printf 'unknown option: %s\n' "$arg" >&2; exit 2 ;;
  esac
done

log()  { printf '%s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

act() {
  case "$MODE" in
    check) printf '  would  %s\n' "$*" ;;
    dry)   printf '  dry    %s\n' "$*" ;;
    *)     "$@" ;;
  esac
}

backup() {
  local f="$1"
  [ -e "$f" ] || return 0
  [ -e "$f.gptk-bak" ] && return 0
  act cp -p "$f" "$f.gptk-bak"
}

stage_file() {
  local src="$1" dst="$2" label="$3"
  if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
    log "  ok      $label"
    return 0
  fi
  [ -f "$src" ] || die "missing source file: $src"
  backup "$dst"
  [ -d "$(dirname "$dst")" ] || act mkdir -p "$(dirname "$dst")"
  act cp -f "$src" "$dst"
  if [ "$MODE" = install ]; then log "  staged  $label"; else log "  plan    $label"; fi
}

link_so() {
  local target="$1" link="$2" label="$3"
  if [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]; then
    log "  ok      $label"
    return 0
  fi
  if [ -e "$link" ] && [ ! -L "$link" ]; then
    backup "$link"
    act rm -f "$link"
  elif [ -L "$link" ]; then
    act rm -f "$link"
  fi
  act ln -s "$target" "$link"
  if [ "$MODE" = install ]; then log "  linked  $label"; else log "  plan    $label"; fi
}

# --- 1. locate the install ---------------------------------------------------
log "== GTA V Enhanced / BridgePlay / D3DMetal setup"

[ -d "$STEAM_SUPPORT" ] || die "Steam not found at $STEAM_SUPPORT"

LIB=""
VDF="$STEAM_SUPPORT/steamapps/libraryfolders.vdf"
CANDIDATES=("$STEAM_SUPPORT")
if [ -f "$VDF" ]; then
  while IFS= read -r p; do CANDIDATES+=("$p"); done < <(sed -n 's/.*"path"[[:space:]]*"\(.*\)".*/\1/p' "$VDF")
fi
for c in "${CANDIDATES[@]}"; do
  if [ -d "$c/steamapps/common/$GAMENAME" ]; then LIB="$c"; break; fi
done
[ -n "$LIB" ] || die "$GAMENAME is not installed in any Steam library (checked ${#CANDIDATES[@]} roots)"

GAME="$LIB/steamapps/common/$GAMENAME"
PFX="$LIB/steamapps/compatdata/$APPID/pfx"
SYS="$PFX/drive_c/windows/system32"

[ -d "$PFX" ] || die "no Wine prefix at $PFX — run the game once from Steam through BridgePlay first"

RUNNER=""
# Pin the runner BridgePlay actually launches this appid with. The glob below takes the last
# alphabetical match, which is not the selected engine once several runners carry GPTK.
BUILD="$(cat "$LIB/steamapps/compatdata/$APPID/notproton-build" 2>/dev/null | head -1)"
if [ -n "$BUILD" ]; then
  C="$BP_SUPPORT/runners/crossover-$BUILD/CrossOver"
  if [ -d "$C/lib64/apple_gptk/wine/x86_64-windows" ] && [ -f "$C/lib64/apple_gptk/external/libd3dshared.dylib" ]; then
    RUNNER="$C"
  fi
fi
if [ -z "$RUNNER" ]; then
  for c in "$BP_SUPPORT"/runners/*/CrossOver; do
    [ -d "$c/lib64/apple_gptk/wine/x86_64-windows" ] || continue
    [ -f "$c/lib64/apple_gptk/external/libd3dshared.dylib" ] || continue
    RUNNER="$c"
  done
fi
[ -n "$RUNNER" ] || die "no BridgePlay runner with Apple GPTK found under $BP_SUPPORT/runners/*/CrossOver"

GPTK="$RUNNER/lib64/apple_gptk"
FW="$GPTK/external/D3DMetal.framework"
FWVER="$(plutil -extract CFBundleShortVersionString raw "$FW/Versions/A/Resources/Info.plist" 2>/dev/null || echo unknown)"
ENGINE_W="$RUNNER/lib/wine/x86_64-windows"
ENGINE_U="$RUNNER/lib/wine/x86_64-unix"

log "  game    $GAME"
log "  prefix  $PFX"
log "  runner  $(basename "$(dirname "$RUNNER")")  (D3DMetal $FWVER)"

# --- 2. engine-level D3D: Apple dxgi + Apple d3d12 ---------------------------
log "== engine: point dxgi and d3d12 at Apple D3DMetal"
stage_file "$GPTK/wine/x86_64-windows/dxgi.dll" "$ENGINE_W/dxgi.dll" "engine dxgi.dll (Apple D3DMetal)"
link_so   "$GPTK/wine/x86_64-unix/dxgi.so"      "$ENGINE_U/dxgi.so" "engine dxgi.so -> libd3dshared"

if [ -L "$ENGINE_W/d3d12.dll" ] && [ "$(readlink "$ENGINE_W/d3d12.dll")" = "$GPTK/wine/x86_64-windows/d3d12.dll" ]; then
  log "  ok      engine d3d12.dll -> Apple D3DMetal"
else
  if [ -f "$ENGINE_W/d3d12.dll" ] && [ ! -L "$ENGINE_W/d3d12.dll" ]; then
    backup "$ENGINE_W/d3d12.dll"
    act rm -f "$ENGINE_W/d3d12.dll"
  fi
  act ln -s "$GPTK/wine/x86_64-windows/d3d12.dll" "$ENGINE_W/d3d12.dll"
  log "  linked  engine d3d12.dll -> Apple D3DMetal"
fi
if [ ! -L "$ENGINE_U/d3d12.so" ]; then
  [ -f "$ENGINE_U/d3d12.so" ] && backup "$ENGINE_U/d3d12.so" && act rm -f "$ENGINE_U/d3d12.so"
  act ln -s "$GPTK/wine/x86_64-unix/d3d12.so" "$ENGINE_U/d3d12.so"
  log "  linked  engine d3d12.so -> libd3dshared"
else
  log "  ok      engine d3d12.so -> libd3dshared"
fi

# --- 2b. launcher D3D11: a DXVK backend the wrapper can select --------------
# Rockstar's launcher paints its CEF window through D3D11 and asks DXGI for
# DXGID3D10CreateDevice, which Apple's D3DMetal does not implement. The 26.3 engine has an
# empty lib/notproton-backends, so the wrapper has no dxgi to stage. Build a dxvk backend
# from the WineCX engine's own DXVK: dxgx.dll IS DXVK's dxgi, and d3d10core is mandatory.
log "== engine: DXVK backend for the launcher's D3D11"
NPB="$RUNNER/lib/notproton-backends"
SRC=""
for c in "$BP_SUPPORT"/engines/*.app/Contents/SharedSupport/CrossOver/lib/notproton-backends \
         "$BP_SUPPORT"/runners/*/CrossOver/lib/notproton-backends; do
  [ -f "$c/rockstar-shim/x86_64-windows/dxgx.dll" ] || continue
  [ -f "$c/dxvk/x86_64-windows/d3d10core.dll" ] || continue
  [ -f "$c/dxvk/x86_64-windows/d3d11.dll" ] || continue
  SRC="$c"; break
done
if [ -n "$SRC" ]; then
  stage_file "$SRC/rockstar-shim/x86_64-windows/dxgx.dll" "$NPB/dxvk/x86_64-windows/dxgi.dll" "lib/notproton-backends/dxvk/x86_64-windows/dxgi.dll (DXVK)"
  stage_file "$SRC/dxvk/x86_64-windows/d3d10core.dll" "$NPB/dxvk/x86_64-windows/d3d10core.dll" "lib/notproton-backends/dxvk/x86_64-windows/d3d10core.dll"
  stage_file "$SRC/dxvk/x86_64-windows/d3d11.dll" "$NPB/dxvk/x86_64-windows/d3d11.dll" "lib/notproton-backends/dxvk/x86_64-windows/d3d11.dll"
else
  warn "no DXVK found in any BridgePlay engine or runner."
  warn "Install the WineCX 11.x engine in BridgePlay (Settings), then run ./install.sh again."
  warn "Without it the Rockstar launcher cannot draw its window and the title never starts."
fi

# --- 2c. DualShock 4: let SDL create the gamepad ----------------------------
# Wine's HID bus prefers the raw HID node for a DualShock 4, and that node is not a gamepad
# to XInput, so the pad stays invisible. DisableHidraw makes the bus use SDL's non-hidraw
# device instead; XInput then sees the pad in slot 0.
WINE_BIN="$RUNNER/lib/wine/x86_64-unix/wine"
if [ -x "$WINE_BIN" ]; then
  log "== controller: DualShock 4 through SDL"
  if [ "$MODE" = install ]; then
    if WINEPREFIX="$PFX" CX_ROOT="$RUNNER" WINEDEBUG=-all "$WINE_BIN" reg add \
         'HKLM\System\CurrentControlSet\Services\winebus' /v DisableHidraw /t REG_DWORD /d 1 /f \
         >/dev/null 2>&1; then
      log "  wrote   winebus DisableHidraw=1"
    else
      warn "could not set winebus DisableHidraw; see docs/TROUBLESHOOTING.md"
    fi
  else
    log "  plan    winebus DisableHidraw=1"
  fi
fi

# --- 3. prefix-level D3D ----------------------------------------------------
log "== prefix: D3DMetal pair, framework, stock fallback"
stage_file "$GPTK/wine/x86_64-windows/d3d12.dll" "$SYS/d3d12_gptk.dll" "system32 d3d12_gptk.dll (Apple D3DMetal)"
stage_file "$GPTK/external/libd3dshared.dylib"  "$SYS/d3d12_gptk.so"  "system32 d3d12_gptk.so"

if [ -d "$SYS/D3DMetal.framework" ] && \
   [ "$(plutil -extract CFBundleShortVersionString raw "$SYS/D3DMetal.framework/Versions/A/Resources/Info.plist" 2>/dev/null || echo none)" = "$FWVER" ]; then
  log "  ok      system32 D3DMetal.framework ($FWVER)"
else
  if [ -d "$SYS/D3DMetal.framework" ] && [ ! -d "$SYS/D3DMetal.framework.gptk-bak" ]; then
    act mv "$SYS/D3DMetal.framework" "$SYS/D3DMetal.framework.gptk-bak"
  fi
  [ -d "$SYS/D3DMetal.framework" ] && act rm -rf "$SYS/D3DMetal.framework"
  act cp -R "$FW" "$SYS/D3DMetal.framework"
  if [ "$MODE" = install ]; then log "  staged  system32 D3DMetal.framework ($FWVER)"; else log "  plan    system32 D3DMetal.framework ($FWVER)"; fi
fi

# the launcher path: keep Wine's own d3d12 under a second name, then install the proxy
# The fallback must be Wine's stock PE. A later run must not copy Apple's PE there: the
# launcher then takes the D3DMetal path the proxy exists to avoid.
STOCK=""
for c in "$SYS/d3d12.dll.gptk-bak" "$ENGINE_W/d3d12.dll.gptk-bak"; do
  if [ -f "$c" ] && ! cmp -s "$c" "$GPTK/wine/x86_64-windows/d3d12.dll"; then STOCK="$c"; break; fi
done
if [ -z "$STOCK" ] && [ -f "$SYS/d3d12.dll" ] && ! cmp -s "$SYS/d3d12.dll" "$GPTK/wine/x86_64-windows/d3d12.dll"; then
  STOCK="$SYS/d3d12.dll"
fi
if [ -z "$STOCK" ]; then
  warn "no stock Wine d3d12 to keep as d3d12_wine.dll; the launcher keeps its builtin d3d12"
elif [ -f "$SYS/d3d12_wine.dll" ] && cmp -s "$STOCK" "$SYS/d3d12_wine.dll"; then
  log "  ok      system32 d3d12_wine.dll (stock fallback)"
else
  [ -f "$SYS/d3d12_wine.dll" ] || backup "$SYS/d3d12_wine.dll"
  act cp -f "$STOCK" "$SYS/d3d12_wine.dll"
  if [ "$MODE" = install ]; then log "  staged  system32 d3d12_wine.dll (stock fallback)"; else log "  plan    system32 d3d12_wine.dll (stock fallback)"; fi
fi
stage_file "$DIST/d3d12.dll" "$SYS/d3d12.dll" "system32 d3d12.dll (agility proxy)"

# Notice: system32 dxgi is NOT touched. The launcher needs DXVK's dxgi, and the wrapper
# stages it there on every launch from the dxvk backend above. Apple's dxgi lives in the
# game folder, where dxgi=n,b picks it up for the game only.

# --- 4. game folder ---------------------------------------------------------
log "== game folder: agility proxy as d3d12.dll and d3d12core.dll"
stage_file "$DIST/d3d12.dll"     "$GAME/d3d12.dll"     "game d3d12.dll"
stage_file "$DIST/d3d12core.dll" "$GAME/d3d12core.dll" "game d3d12core.dll (exports D3D12SDKVersion 619)"
# Apple's dxgi beside the exe: the game's process must get D3DMetal's DXGI (it accepts the
# null factory D3D12CreateDevice passes), while the launcher keeps DXVK's D3D11-capable one
# from system32. dxgi=n,b in the gamefix makes this pair win over system32.
stage_file "$GPTK/wine/x86_64-windows/dxgi.dll" "$GAME/dxgi.dll" "game dxgi.dll (Apple D3DMetal)"
stage_file "$GPTK/external/libd3dshared.dylib"  "$GAME/dxgi.so"  "game dxgi.so"

# --- 5. BridgePlay gamefix --------------------------------------------------
log "== BridgePlay gamefix"
CONF="$BP_SUPPORT/gamefixes/$APPID.conf"
# Keep a choice made with ./perf.sh: an install must not silently turn DLSS or the HUD off.
NVAPI_WANT=0
HUD_WANT=""
BACKEND_WANT=dxvk
[ -f "$PFX/.d3d11-apple" ] && BACKEND_WANT=d3dmetal
if [ -f "$CONF" ]; then
  v=$(sed -n 's/^NVAPI=\([01]\)$/\1/p' "$CONF" | head -1)
  if [ "$v" = 1 ]; then warn "NVAPI=1 is not supported here; writing NVAPI=0"; fi
  v=$(sed -n 's/^MTL_HUD_ENABLED=\([01]\)$/\1/p' "$CONF" | head -1); [ -n "$v" ] && HUD_WANT=$v
fi
CONF_BODY="# GTA V Enhanced under BridgePlay + Apple D3DMetal (managed by gta5-enhanced-gptk)
NVAPI=$NVAPI_WANT
# BACKEND picks what BridgePlay stages for the launcher's D3D11: dxvk by default, or
# d3dmetal when tools/set-d3d11-backend.py apple has staged Apple's pair and left the
# .d3d11-apple marker in the prefix.
BACKEND=$BACKEND_WANT
ROCKSTAR_SHIM=1
ARGS=-nobattleye
# dxgi=n,b loads the game's own Apple dxgi from the game folder, so the launcher gets
# DXVK's dxgi from system32 and the game gets Apple's. d3d12core=n,b sends the game's
# Agility activation to the proxy; without it Wine loads its own stub, whose
# D3D12GetInterface aborts with \"unimplemented function\" (ERR_GFX_INIT).
DLLOVERRIDES=dxgi=n,b;d3d12=n,b;d3d12core=n,b;d3d11=n,b;d3d10core=n,b
"
[ -z "$HUD_WANT" ] || CONF_BODY="${CONF_BODY}MTL_HUD_ENABLED=$HUD_WANT
"
if [ -f "$CONF" ] && [ "$(cat "$CONF")" = "$(printf '%s' "$CONF_BODY")" ]; then
  log "  ok      gamefixes/$APPID.conf"
else
  backup "$CONF"
  if [ "$MODE" = check ] || [ "$MODE" = dry ]; then
    act write "$CONF"
  else
    mkdir -p "$(dirname "$CONF")"
    printf '%s' "$CONF_BODY" > "$CONF"
  fi
  if [ "$MODE" = install ]; then log "  wrote   gamefixes/$APPID.conf"; else log "  plan    gamefixes/$APPID.conf"; fi
fi

# --- 5b. NVAPI stays off ----------------------------------------------------
# Apple's nvapi64/nvngx pair would map DLSS to MetalFX, but staging it into lib/wine makes
# the Rockstar launcher's CEF load Apple's builtin NVAPI and abort with
# EXCEPTION_WINE_ASSERTION (0x80000101) during the title list fetch. The launcher then
# closes before the game starts. DLSS is not available on this stack; NVAPI=0 is written
# above and ./perf.sh refuses to turn it on.

# --- 6. Steam launch options ------------------------------------------------
log "== Steam launch options"
if [ -x "$HERE/tools/set-launch-options.py" ]; then
  if [ "$MODE" != install ]; then
    "$HERE/tools/set-launch-options.py" --appid "$APPID" --check || true
  else
    "$HERE/tools/set-launch-options.py" --appid "$APPID" --value "WINEMSYNC=1 CX_GRAPHICS_BACKEND=$BACKEND_WANT %command%" || \
      warn "launch options unchanged; set them by hand: WINEMSYNC=1 CX_GRAPHICS_BACKEND=$BACKEND_WANT %command%"
  fi
fi

# --- 6. video settings: a windowed mode so alt-tab survives -----------------
# The game asks WIN32 for a display mode, Wine answers -2, and a fullscreen swapchain does
# not resume when focus returns. Windowed Borderless never changes the mode, and
# PauseOnFocusLoss=0 keeps the simulation alive while another app is in front.
if [ -x "$HERE/tools/set-video-settings.py" ] && "$HERE/tools/set-video-settings.py" --check >/dev/null 2>&1; then
  log "== video settings"
  if [ "$MODE" = install ] && [ "${GTA5_KEEP_VIDEO:-0}" != 1 ]; then
    "$HERE/tools/set-video-settings.py" --mode windowed --pause-on-focus-loss off || \
      warn "could not write settings.xml; quit the game and run ./install.sh again"
  else
    "$HERE/tools/set-video-settings.py" --check
  fi
fi

# --- 7. summary -------------------------------------------------------------
log ""
if [ "$MODE" = check ]; then
  log "check complete: no files were changed."
elif [ "$MODE" = dry ]; then
  log "dry run complete: no files were changed."
else
  log "done. Start Grand Theft Auto V Enhanced from Steam."
  log "story mode only: BattlEye is disabled by -nobattleye (GTA Online will not work)."
fi
