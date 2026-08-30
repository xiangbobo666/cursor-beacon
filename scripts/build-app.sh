#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build -c release --product CursorBeacon
BIN="$(swift build -c release --show-bin-path)/CursorBeacon"
APP="$ROOT/dist/CursorBeacon.app"
ZIP="$ROOT/dist/CursorBeacon-macos.zip"
ICONSET="$ROOT/dist/AppIcon.iconset"
ICNS="$ROOT/dist/AppIcon.icns"
SRC_ICON="$ROOT/app/AppIcon.png"

rm -rf "$APP" "$ICONSET" "$ICNS" "$ZIP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/hooks"

if [[ -f "$SRC_ICON" ]]; then
  mkdir -p "$ICONSET"
  sips -z 16 16     "$SRC_ICON" --out "$ICONSET/icon_16x16.png" >/dev/null
  sips -z 32 32     "$SRC_ICON" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
  sips -z 32 32     "$SRC_ICON" --out "$ICONSET/icon_32x32.png" >/dev/null
  sips -z 64 64     "$SRC_ICON" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
  sips -z 128 128   "$SRC_ICON" --out "$ICONSET/icon_128x128.png" >/dev/null
  sips -z 256 256   "$SRC_ICON" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
  sips -z 256 256   "$SRC_ICON" --out "$ICONSET/icon_256x256.png" >/dev/null
  sips -z 512 512   "$SRC_ICON" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
  sips -z 512 512   "$SRC_ICON" --out "$ICONSET/icon_512x512.png" >/dev/null
  sips -z 1024 1024 "$SRC_ICON" --out "$ICONSET/icon_512x512@2x.png" >/dev/null
  iconutil -c icns "$ICONSET" -o "$ICNS"
  cp "$ICNS" "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "$ICONSET"
fi

cp "$BIN" "$APP/Contents/MacOS/CursorBeacon"
cp "$ROOT/hooks/publish.py" "$ROOT/hooks/install.py" "$APP/Contents/Resources/hooks/"
chmod +x "$APP/Contents/MacOS/CursorBeacon" "$APP/Contents/Resources/hooks/"*.py
cp "$ROOT/app/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

codesign --force --deep --sign - "$APP" 2>/dev/null || true
xattr -cr "$APP" 2>/dev/null || true

ditto -c -k --keepParent "$APP" "$ZIP"

echo "built $APP"
echo "zip    $ZIP"
