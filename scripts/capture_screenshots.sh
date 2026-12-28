#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BIN="$ROOT_DIR/build/NiscalaSCP.app/Contents/MacOS/NiscalaSCP"
OUT_DIR="$ROOT_DIR/docs/screenshots"

if [[ ! -x "$APP_BIN" ]]; then
    "$ROOT_DIR/scripts/bundle.sh"
fi

echo "Capturing NiscalaSCP screenshots into $OUT_DIR..."
"$APP_BIN" --capture-screenshots "$OUT_DIR"
ls -lh "$OUT_DIR"
