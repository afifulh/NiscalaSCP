#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="NiscalaSCP"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
FRAMEWORKS_DIR="$CONTENTS/Frameworks"
RESOURCES_DIR="$CONTENTS/Resources"

if [[ -z "${SDKROOT:-}" && -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi

# Target kompilasi (sesuai Package.swift dan cask). Gerbang minos memakai batas tetap di check_minos.sh.
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.0}"

echo "Building $APP_NAME (release)..."
cd "$ROOT_DIR"
swift build -c release --build-system native --disable-sandbox

BIN_PATH="$(swift build -c release --build-system native --disable-sandbox --show-bin-path)/$APP_NAME"

echo "Creating standalone $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$FRAMEWORKS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS/Info.plist"
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi
chmod +x "$MACOS_DIR/$APP_NAME"

# Pass 1: Recursively copy all Homebrew / non-system dylibs (including @loader_path siblings)
collect_dylibs() {
    local src_bin="$1"
    local src_dir
    src_dir="$(cd "$(dirname "$src_bin")" && pwd)"

    local deps
    deps="$(otool -L "$src_bin" | tail -n +2 | awk '{print $1}' | grep -E '^(/opt/homebrew/|/usr/local/|@loader_path/|@rpath/)' || true)"

    for dep in $deps; do
        local resolved="$dep"
        if [[ "$dep" == @loader_path/* ]]; then
            resolved="$src_dir/${dep#@loader_path/}"
        elif [[ "$dep" == @rpath/* ]]; then
            resolved="$src_dir/${dep#@rpath/}"
        fi
        [[ ! -f "$resolved" ]] && continue

        local base
        base="$(basename "$resolved")"
        local dest="$FRAMEWORKS_DIR/$base"

        if [[ ! -f "$dest" ]]; then
            cp -L "$resolved" "$dest"
            chmod 755 "$dest"
            collect_dylibs "$resolved"
        fi
    done
}

echo "Collecting dynamic libraries into Frameworks/..."
collect_dylibs "$MACOS_DIR/$APP_NAME"

# Pass 2: Rewrite install_name IDs and inter-library paths inside Frameworks/
for lib in "$FRAMEWORKS_DIR"/*.dylib; do
    [[ ! -f "$lib" ]] && continue
    base="$(basename "$lib")"
    install_name_tool -id "@loader_path/$base" "$lib" 2>/dev/null || true
    for dep in $(otool -L "$lib" | tail -n +3 | awk '{print $1}' | grep -E '^(/opt/homebrew/|/usr/local/|@rpath/)' || true); do
        dep_base="$(basename "$dep")"
        install_name_tool -change "$dep" "@loader_path/$dep_base" "$lib" 2>/dev/null || true
    done
done

# Pass 3: Rewrite main binary references to @executable_path/../Frameworks/
for dep in $(otool -L "$MACOS_DIR/$APP_NAME" | tail -n +2 | awk '{print $1}' | grep -E '^(/opt/homebrew/|/usr/local/)' || true); do
    dep_base="$(basename "$dep")"
    install_name_tool -change "$dep" "@executable_path/../Frameworks/$dep_base" "$MACOS_DIR/$APP_NAME" 2>/dev/null || true
done

# Verify zero external Homebrew references remain
if otool -L "$MACOS_DIR/$APP_NAME" "$FRAMEWORKS_DIR"/*.dylib 2>/dev/null | grep -E '/opt/homebrew/|/usr/local/' >/dev/null; then
    echo "ERROR: Remaining Homebrew dylib reference detected!"
    otool -L "$MACOS_DIR/$APP_NAME" "$FRAMEWORKS_DIR"/*.dylib | grep -E '/opt/homebrew/|/usr/local/'
    exit 1
fi

echo "Verified: 0 external Homebrew dylib references!"

# Gerbang: semua Mach-O harus arm64 dan minos <= 14.0. Gagal = build gagal.
# Build lokal di macOS 15/26 bisa memakai ALLOW_HIGHER_MINOS=1 (ditolak di CI).
"$ROOT_DIR/scripts/check_minos.sh" "$APP_BUNDLE"

echo "Signing standalone bundle..."
for lib in "$FRAMEWORKS_DIR"/*.dylib; do
    [[ -f "$lib" ]] && codesign --force --sign - "$lib" >/dev/null 2>&1 || true
done
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "Done! Standalone bundle ready: open \"$APP_BUNDLE\""
