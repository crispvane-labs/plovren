#!/usr/bin/env bash
set -euo pipefail

# Builds the Release Plovren.app and packages it as a compressed, verified disk image
# containing Plovren.app and an /Applications shortcut.
# Usage: ./scripts/build_dmg.sh [output.dmg]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT_DIR"

OUTPUT_DMG="${1:-dist/Plovren-0.1.0-arm64.dmg}"
STAGING_DIR="dist/dmg-staging"

./scripts/build_app.sh release

rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR" "$(dirname "$OUTPUT_DMG")"
# ditto preserves the code signature exactly.
ditto "dist/Plovren.app" "$STAGING_DIR/Plovren.app"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$OUTPUT_DMG"
hdiutil create -volname "Plovren" -srcfolder "$STAGING_DIR" -fs HFS+ -format UDZO -ov "$OUTPUT_DMG" >/dev/null
rm -rf "$STAGING_DIR"

hdiutil verify "$OUTPUT_DMG" >/dev/null
echo "Built and verified disk image at: $OUTPUT_DMG"
