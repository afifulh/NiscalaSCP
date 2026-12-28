#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="NiscalaSCP"
VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")}"
ARCH="$(uname -m)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$ROOT_DIR/build/$APP_NAME.app"

"$ROOT_DIR/scripts/bundle.sh"

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

# 1. Create .zip for GitHub Releases Auto-Updater
ZIP_NAME="${APP_NAME}-${VERSION}-${ARCH}.zip"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
echo "Creating $ZIP_PATH..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

# 2. Create .dmg with Applications symlink
DMG_STAGING="$DIST_DIR/dmg-staging"
DMG_NAME="${APP_NAME}-${VERSION}-${ARCH}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

echo "Creating $DMG_PATH..."
hdiutil create -volname "$APP_NAME $VERSION" \
    -srcfolder "$DMG_STAGING" \
    -ov -format UDZO \
    "$DMG_PATH" >/dev/null
rm -rf "$DMG_STAGING"

# 3. Generate SHA256SUMS.txt
echo "Generating SHA256SUMS.txt..."
(
    cd "$DIST_DIR"
    shasum -a 256 "$ZIP_NAME" "$DMG_NAME" > SHA256SUMS.txt
)

echo "Release artifacts ready in $DIST_DIR:"
ls -lh "$DIST_DIR"
cat "$DIST_DIR/SHA256SUMS.txt"
