#!/bin/bash
# Voice Maker. Copyright (C) 2026 RenaudWay Corp. Free software under the GNU GPL v3 or later (see LICENSE).
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds "Voice Maker.app": a self-contained Mac app (Apple Silicon, macOS 12 or later).
# eSpeak NG and all its voices are inside the app (espeak/), so nothing needs installing.
#   ./build.sh <output folder>      makes <output folder>/Voice Maker.app (replaces an older build there)
# Needs only the Xcode command line tools (swiftc, iconutil, codesign).
# espeak/espeak-ng and espeak/vm-speak were built from the official eSpeak NG 1.52.0 source
# (cmake, -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0, no pcaudio/mbrola/sonic, static library);
# vm-speak.c is linked against that library: see HOW-IT-WAS-BUILT.txt.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:?give the folder to build into}"
APP="$OUT/Voice Maker.app"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/voice-maker.XXXXXX")"
STAGE="$WORK/Voice Maker.app"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources"

swiftc -O -target arm64-apple-macos12.0 -o "$STAGE/Contents/MacOS/Voice Maker" "$HERE/main.swift"
cp -R "$HERE/web" "$STAGE/Contents/Resources/web"
mkdir "$STAGE/Contents/Resources/espeak"
cp "$HERE/espeak/espeak-ng" "$HERE/espeak/vm-speak" "$STAGE/Contents/Resources/espeak/"
cp -R "$HERE/espeak/espeak-ng-data" "$STAGE/Contents/Resources/espeak/"
cp "$HERE/espeak/COPYING (eSpeak NG licence, GPL v3).txt" "$STAGE/Contents/Resources/"

SET="$WORK/icon.iconset"; mkdir "$SET"
PNG="$HERE/icon/Voice Maker icon.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$PNG" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$PNG" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$STAGE/Contents/Resources/AppIcon.icns"

cat > "$STAGE/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Voice Maker</string>
  <key>CFBundleDisplayName</key><string>Voice Maker</string>
  <key>CFBundleIdentifier</key><string>com.renaudway.voicemaker</string>
  <key>CFBundleExecutable</key><string>Voice Maker</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>LSArchitecturePriority</key><array><string>arm64</string></array>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>RenaudWay Corp. Speech by eSpeak NG (GPL v3).</string>
</dict></plist>
EOF
printf 'APPL????' > "$STAGE/Contents/PkgInfo"

# sign locally (inside out), so macOS treats the bundled tools as part of the app
codesign --force --sign - "$STAGE/Contents/Resources/espeak/espeak-ng" "$STAGE/Contents/Resources/espeak/vm-speak"
codesign --force --sign - "$STAGE"
codesign --verify --deep --strict "$STAGE"

mkdir -p "$OUT"
rm -rf "$APP"
ditto "$STAGE" "$APP"
rm -rf "$WORK"
echo "Made $APP"
