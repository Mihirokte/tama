#!/bin/zsh
# Builds tama as a universal (arm64 + x86_64) .app, ad-hoc signed.
# Usage: scripts/build-app.sh [--dmg] [--debug-hooks]
#   --dmg          also build build/tama-<version>.dmg
#   --debug-hooks  include the scripted-recording hooks (never ship this)
set -euo pipefail
cd "${0:A:h}/.."
VERSION=${TAMA_VERSION:-1.0.0}
FLAGS=(-c release --arch arm64 --arch x86_64)
[[ " $* " == *" --debug-hooks "* ]] && FLAGS+=(-Xswiftc -DMAGICBALL_DEBUG_HOOKS)
swift build "${FLAGS[@]}"
BIN=$(swift build "${FLAGS[@]}" --show-bin-path)/MagicBall
APP=build/tama.app
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MagicBall"
# Ship without local symbol names; keep only what the runtime needs.
[[ " $* " == *" --debug-hooks "* ]] || strip -x "$APP/Contents/MacOS/MagicBall"
# The doctor and its agent brief ship inside the app (right-click → Doctor…).
cp scripts/doctor.sh docs/AGENT_FIX_PROMPT.md "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.magicball.app</string>
  <key>CFBundleName</key><string>tama</string>
  <key>CFBundleDisplayName</key><string>tama</string>
  <key>CFBundleExecutable</key><string>MagicBall</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>tama listens when you click the ball.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>tama turns your speech into a request for your AI agent.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/MagicBall"))"
if [[ " $* " == *" --dmg "* ]]; then
  DMG=build/tama-$VERSION.dmg
  rm -f "$DMG"
  STAGE=$(mktemp -d); cp -R "$APP" "$STAGE/"; ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "tama" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
  rm -rf "$STAGE"
  shasum -a 256 "$DMG" | tee "$DMG.sha256"
  echo "Built $DMG"
fi
