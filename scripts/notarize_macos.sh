#!/usr/bin/env bash
set -euo pipefail

# Direct Notarized macOS Signing & Notarization Script (Developer ID CA G2)
# Usage:
#   DEVELOPER_ID_IDENTITY="Developer ID Application: <Org> (<TEAM_ID>)" \
#   NOTARY_PROFILE="plovren-notary" \
#   ./scripts/notarize_macos.sh

: "${DEVELOPER_ID_IDENTITY:?Set DEVELOPER_ID_IDENTITY to your Developer ID Application (G2) signing identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to your xcrun notarytool keychain profile name}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

./scripts/build_app.sh release

APP_PATH="dist/Plovren.app"
ZIP_PATH="dist/Plovren-0.1.0-arm64.zip"

echo "Signing $APP_PATH with Hardened Runtime & RFC 3161 timestamp..."
codesign --force --deep --options runtime --timestamp \
  --sign "$DEVELOPER_ID_IDENTITY" "$APP_PATH"

codesign --verify --deep --strict --verbose=2 "$APP_PATH"

echo "Archiving for Apple notarytool..."
rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"

echo "Submitting to Apple Notarization service..."
xcrun notarytool submit "$ZIP_PATH" --keychain-profile "$NOTARY_PROFILE" --wait

echo "Stapling notarization ticket..."
xcrun stapler staple "$APP_PATH"
spctl -a -vv "$APP_PATH"
echo "Notarization and Gatekeeper verification succeeded: $APP_PATH"
