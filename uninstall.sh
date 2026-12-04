#!/usr/bin/env bash
# Undo everything install.sh wrote, using the .gptk-bak copies it left behind.
#   ./uninstall.sh [--check] [--dry-run]
set -euo pipefail

APPID=3240220
GAMENAME="Grand Theft Auto V Enhanced"
STEAM_SUPPORT="${STEAM_SUPPORT:-$HOME/Library/Application Support/Steam}"
BP_SUPPORT="${BP_SUPPORT:-$HOME/Library/Application Support/bridgeplay}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE=install

for arg in "$@"; do
  case "$arg" in
    --check) MODE=check ;;
    --dry-run) [ "$MODE" = install ] && MODE=dry ;;
    -h|--help) sed -n '2,5p' "$0"; exit 0 ;;
    *) printf 'unknown option: %s\n' "$arg" >&2; exit 2 ;;
  esac
done

log() { printf '%s\n' "$*"; }
act() { case "$MODE" in check) printf '  would  %s\n' "$*" ;; dry) printf '  dry    %s\n' "$*" ;; *) "$@" ;; esac; }

restore() {
  local f="$1"
  if [ -e "$f.gptk-bak" ]; then act mv -f "$f.gptk-bak" "$f"; if [ "$MODE" = install ]; then log "  restored $f"; fi; return 0; fi
  if [ -e "$f" ]; then act rm -rf "$f"; if [ "$MODE" = install ]; then log "  removed  $f"; fi; fi
}

LIB=""
CANDIDATES=("$STEAM_SUPPORT")
[ -f "$STEAM_SUPPORT/steamapps/libraryfolders.vdf" ] && while IFS= read -r p; do CANDIDATES+=("$p"); done \
  < <(sed -n 's/.*"path"[[:space:]]*"\(.*\)".*/\1/p' "$STEAM_SUPPORT/steamapps/libraryfolders.vdf")
for c in "${CANDIDATES[@]}"; do [ -d "$c/steamapps/common/$GAMENAME" ] && LIB="$c" && break; done
[ -n "$LIB" ] || { echo "game not installed" >&2; exit 1; }

GAME="$LIB/steamapps/common/$GAMENAME"
PFX="$LIB/steamapps/compatdata/$APPID/pfx"
SYS="$PFX/drive_c/windows/system32"

RUNNER=""
BUILD="$(cat "$LIB/steamapps/compatdata/$APPID/notproton-build" 2>/dev/null | head -1)"
if [ -n "$BUILD" ] && [ -d "$BP_SUPPORT/runners/crossover-$BUILD/CrossOver/lib64/apple_gptk" ]; then
  RUNNER="$BP_SUPPORT/runners/crossover-$BUILD/CrossOver"
fi
if [ -z "$RUNNER" ]; then
  for c in "$BP_SUPPORT"/runners/*/CrossOver; do
    [ -d "$c/lib64/apple_gptk" ] && RUNNER="$c"
  done
fi
ENGINE_W=""; ENGINE_U=""
[ -n "$RUNNER" ] && ENGINE_W="$RUNNER/lib/wine/x86_64-windows" && ENGINE_U="$RUNNER/lib/wine/x86_64-unix"

log "== removing game patches"
restore "$GAME/d3d12.dll"
restore "$GAME/d3d12core.dll"
restore "$GAME/dxgi.dll"
restore "$GAME/dxgi.so"

log "== removing prefix patches"
restore "$SYS/d3d12_gptk.dll"
restore "$SYS/d3d12_gptk.so"
restore "$SYS/D3DMetal.framework"
restore "$SYS/d3d12_wine.dll"
restore "$SYS/d3d12.dll"

SETTINGS="$(find "$PFX/drive_c/users" -path '*/Documents/Rockstar Games/GTAV Enhanced/settings.xml' -print -quit 2>/dev/null || true)"
if [ -n "$SETTINGS" ] && [ -f "$SETTINGS.gptk-bak" ]; then
  log "== restoring video settings"
  restore "$SETTINGS"
fi

if [ -n "$ENGINE_W" ]; then
  log "== removing engine patches"
  restore "$ENGINE_W/dxgi.dll"
  if [ -L "$ENGINE_U/dxgi.so" ]; then act rm -f "$ENGINE_U/dxgi.so"; if [ "$MODE" = install ]; then log "  removed  $ENGINE_U/dxgi.so"; fi; fi
  restore "$ENGINE_W/d3d12.dll"
  if [ -L "$ENGINE_U/d3d12.so" ]; then act rm -f "$ENGINE_U/d3d12.so"; if [ "$MODE" = install ]; then log "  removed  $ENGINE_U/d3d12.so"; fi; fi
  for f in nvapi64.dll nvngx.dll; do restore "$ENGINE_W/$f"; done
  for f in nvapi64.so nvngx.so; do restore "$ENGINE_U/$f"; done
  NPB="$RUNNER/lib/notproton-backends/dxvk/x86_64-windows"
  if [ -d "$NPB" ]; then
    for f in dxgi.dll d3d10core.dll d3d11.dll; do restore "$NPB/$f"; done
    act rmdir "$NPB" "$RUNNER/lib/notproton-backends/dxvk" "$RUNNER/lib/notproton-backends" 2>/dev/null || true
  fi
fi

WINE_BIN="$RUNNER/lib/wine/x86_64-unix/wine"
if [ -n "$RUNNER" ] && [ -x "$WINE_BIN" ] && \
   WINEPREFIX="$PFX" CX_ROOT="$RUNNER" WINEDEBUG=-all "$WINE_BIN" reg query \
     'HKLM\System\CurrentControlSet\Services\winebus' /v DisableHidraw >/dev/null 2>&1; then
  if [ "$MODE" = install ]; then
    if WINEPREFIX="$PFX" CX_ROOT="$RUNNER" WINEDEBUG=-all "$WINE_BIN" reg delete \
         'HKLM\System\CurrentControlSet\Services\winebus' /v DisableHidraw /f >/dev/null 2>&1; then
      log "  removed  winebus DisableHidraw"
    else
      log "  warning: could not remove winebus DisableHidraw"
    fi
  else
    log "  would    delete winebus DisableHidraw"
  fi
fi

log "== restoring BridgePlay gamefix and Steam launch options"
restore "$BP_SUPPORT/gamefixes/$APPID.conf"
for f in "$STEAM_SUPPORT"/userdata/*/config/localconfig.vdf; do
  [ -f "$f.gptk-bak" ] || continue
  # Only this app's key: restoring the whole file would revert every other title too.
  if [ "$MODE" = install ]; then
    "$HERE/tools/set-launch-options.py" --appid "$APPID" --restore --file "$f" --backup "$f.gptk-bak" || \
      echo "  warning: could not restore LaunchOptions in $f"
  else
    "$HERE/tools/set-launch-options.py" --appid "$APPID" --restore --file "$f" --backup "$f.gptk-bak" --check || true
  fi
done

log ""
if [ "$MODE" = install ]; then
  log "uninstalled. Steam 'Verify integrity of game files' restores any shipped file left over."
fi
