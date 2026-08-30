#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build -c release --product CursorBeacon
BIN="$(swift build -c release --show-bin-path)/CursorBeacon"
APP="$ROOT/dist/CursorBeacon.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/hooks"
cp "$BIN" "$APP/Contents/MacOS/CursorBeacon"
cp "$ROOT/hooks/publish.py" "$ROOT/hooks/install.py" "$APP/Contents/Resources/hooks/"
chmod +x "$APP/Contents/MacOS/CursorBeacon" "$APP/Contents/Resources/hooks/"*.py
cp "$ROOT/app/Info.plist" "$APP/Contents/Info.plist"

echo "built $APP"
