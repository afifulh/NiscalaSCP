#!/usr/bin/env bash
# Tes check_minos.sh dengan binari sungguhan dari clang.
# arm64 minos 14.0 harus lulus; minos 15.0, x86_64, dan batas 13.0 harus gagal.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK="$ROOT/scripts/check_minos.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

printf 'int main(void) { return 0; }\n' > "$WORK/main.c"

# build <nama-kasus> <arch> <minos>
build() {
    mkdir -p "$WORK/$1/Contents/MacOS"
    clang -arch "$2" -mmacosx-version-min="$3" "$WORK/main.c" -o "$WORK/$1/Contents/MacOS/bin"
}

# expect <lulus|gagal> <nama-kasus> [batas]
expect() {
    local want="$1" name="$2" status=0
    "$CHECK" "$WORK/$name" "${3:-14.0}" >/dev/null 2>&1 || status=$?
    local got=gagal
    [[ $status -eq 0 ]] && got=lulus
    if [[ "$got" == "$want" ]]; then
        echo "PASS $name (harapan $want)"
    else
        echo "FAIL $name: harapan $want, hasil $got"
        exit 1
    fi
}

build arm64_14 arm64 14.0
build arm64_15 arm64 15.0
build x86_64_14 x86_64 14.0

expect lulus arm64_14
expect gagal arm64_15
expect gagal x86_64_14
expect gagal arm64_14 13.0

echo "Semua tes check_minos lulus."
