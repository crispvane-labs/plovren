#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-debug}"
if [ "$CONFIG" != "debug" ] && [ "$CONFIG" != "release" ]; then
  echo "Usage: $0 [debug|release]" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

echo "Building PlovrenApp ($CONFIG)..."
swift build -c "$CONFIG" --product PlovrenApp

BIN_PATH=".build/$CONFIG/PlovrenApp"
APP_DIR="dist/Plovren.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/PlovrenApp"
chmod +x "$MACOS_DIR/PlovrenApp"
cp "Sources/PlovrenApp/Resources/PrivacyInfo.xcprivacy" "$RESOURCES_DIR/PrivacyInfo.xcprivacy"
cp "Sources/PlovrenApp/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Plovren</string>
    <key>CFBundleExecutable</key>
    <string>PlovrenApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.crispvanelabs.plovren</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Plovren</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>5</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 CrispVane Labs. All rights reserved.</string>
</dict>
</plist>
PLIST

# Local ad-hoc signature so macOS Accessibility permissions bind consistently during development.
# The bundle holds a single executable, so it is signed directly (Apple discourages signing with --deep).
codesign --force --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

# Zero-PII gate: the shipped executable must not embed a build-machine path.
if strings -a "$MACOS_DIR/PlovrenApp" | grep -E '/Users/|/home/|/private/(tmp|var)/|/var/(folders|tmp)/' >/dev/null; then
  echo "ERROR: build-machine path found inside $MACOS_DIR/PlovrenApp" >&2
  exit 1
fi

echo "Built bundle at: $APP_DIR"
