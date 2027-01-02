#!/usr/bin/env bash
# Tes check_minos.sh dengan binari sungguhan dari clang.
# Batas default 26.0: arm64 minos 26.0 lulus; minos 27.0, x86_64, dan batas 25.0 gagal.
# Dibahas juga: dylib minos 27 di dalam bundle, bundle tanpa Mach-O, dan bahwa ALLOW_HIGHER_MINOS tidak melonggarkan gerbang.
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
    "$CHECK" "$WORK/$name" "${3:-26.0}" >/dev/null 2>&1 || status=$?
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

build arm64_26 arm64 26.0
build arm64_27 arm64 27.0
build x86_64_26 x86_64 26.0
build_app_with_lib app26_lib26 26.0 26.0
build_app_with_lib app26_lib27 26.0 27.0
mkdir -p "$WORK/kosong/Contents"
printf 'tidak ada mach-o\n' > "$WORK/kosong/Contents/README.txt"

expect lulus arm64_26
expect gagal arm64_27
expect gagal x86_64_26
expect gagal arm64_26 25.0
expect lulus app26_lib26
expect gagal app26_lib27
expect gagal kosong

# Tidak ada override: ALLOW_HIGHER_MINOS tidak boleh melonggarkan gerbang, dengan atau tanpa CI.
expect_cmd gagal "ALLOW_HIGHER_MINOS diabaikan (CI tidak diatur)" env -u CI ALLOW_HIGHER_MINOS=1 "$CHECK" "$WORK/arm64_27"
expect_cmd gagal "ALLOW_HIGHER_MINOS diabaikan (CI=true)" env CI=true ALLOW_HIGHER_MINOS=1 "$CHECK" "$WORK/arm64_27"

echo "Semua tes check_minos lulus."
