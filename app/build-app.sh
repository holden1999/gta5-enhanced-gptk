#!/usr/bin/env bash
# Build ~/Applications/GTA V Enhanced.app (a launcher shell, not a native port).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$HOME/Applications/GTA V Enhanced.app"
ICON="$HOME/Library/Application Support/bridgeplay/launchers/3240220/game.icns"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$HERE/Info.plist" "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
cp "$HERE/launch" "$APP/Contents/MacOS/launch"
cp "$HERE/../tools/set-video-settings.py" "$APP/Contents/Resources/set-video-settings.py"
chmod +x "$APP/Contents/MacOS/launch"
[ -f "$ICON" ] && cp "$ICON" "$APP/Contents/Resources/game.icns"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
codesign --verify --deep --strict "$APP" 2>/dev/null || true
echo "built $APP"
"$APP/Contents/MacOS/launch" --check
