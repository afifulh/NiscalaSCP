#!/usr/bin/env bash
# Tes check_minos.sh dengan binari sungguhan dari clang.
# Batas default 14.0: arm64 minos 14.0 lulus; minos 15.0, x86_64, dan batas 13.0 gagal.
# Dibahas juga: dylib minos 15 di dalam bundle, bundle tanpa Mach-O, dan override ALLOW_HIGHER_MINOS.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHECK="$ROOT/scripts/check_minos.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

printf 'int main(void) { return 0; }\n' > "$WORK/main.c"

# build <nama-kasus> <arch> <minos>: satu executable
build() {
    mkdir -p "$WORK/$1/Contents/MacOS"
    clang -arch "$2" -mmacosx-version-min="$3" "$WORK/main.c" -o "$WORK/$1/Contents/MacOS/bin"
}

# build_app_with_lib <nama-kasus> <minos-app> <minos-dylib>: bundle berisi executable dan dylib di Frameworks
build_app_with_lib() {
    mkdir -p "$WORK/$1/Contents/MacOS" "$WORK/$1/Contents/Frameworks"
    clang -arch arm64 -mmacosx-version-min="$2" "$WORK/main.c" -o "$WORK/$1/Contents/MacOS/bin"
    clang -dynamiclib -arch arm64 -mmacosx-version-min="$3" "$WORK/main.c" -o "$WORK/$1/Contents/Frameworks/libdemo.dylib"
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

# expect_cmd <lulus|gagal> <label> <perintah...>: untuk kasus yang memakai env
expect_cmd() {
    local want="$1" label="$2" status=0
    shift 2
    "$@" >/dev/null 2>&1 || status=$?
    local got=gagal
    [[ $status -eq 0 ]] && got=lulus
    if [[ "$got" == "$want" ]]; then
        echo "PASS $label (harapan $want)"
    else
        echo "FAIL $label: harapan $want, hasil $got"
        exit 1
    fi
}

build arm64_14 arm64 14.0
build arm64_15 arm64 15.0
build x86_64_14 x86_64 14.0
build_app_with_lib app14_lib14 14.0 14.0
build_app_with_lib app14_lib15 14.0 15.0
mkdir -p "$WORK/kosong/Contents"
printf 'tidak ada mach-o\n' > "$WORK/kosong/Contents/README.txt"

expect lulus arm64_14
expect gagal arm64_15
expect gagal x86_64_14
expect gagal arm64_14 13.0
expect lulus app14_lib14
expect gagal app14_lib15
expect gagal kosong

# Override lokal: hanya berlaku di luar CI, dan tidak melonggarkan arsitektur.
expect_cmd lulus "override lokal (CI tidak diatur)" env -u CI ALLOW_HIGHER_MINOS=1 "$CHECK" "$WORK/arm64_15"
expect_cmd gagal "override ditolak di CI" env CI=true ALLOW_HIGHER_MINOS=1 "$CHECK" "$WORK/arm64_15"
expect_cmd gagal "override tidak melonggarkan arsitektur" env -u CI ALLOW_HIGHER_MINOS=1 "$CHECK" "$WORK/x86_64_14"
expect_cmd gagal "tanpa override, minos 15 tetap gagal" env -u CI -u ALLOW_HIGHER_MINOS "$CHECK" "$WORK/arm64_15"

echo "Semua tes check_minos lulus."
