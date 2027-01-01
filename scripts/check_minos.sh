#!/usr/bin/env bash
# Gagal bila ada Mach-O di dalam bundle yang bukan arm64 atau minos-nya melebihi GATE_MAX_MINOS.
# Pakai: scripts/check_minos.sh <NiscalaSCP.app> [batas-minos]
#
# GATE_MAX_MINOS adalah konstanta, tidak dibaca dari lingkungan. Argumen kedua hanya untuk tes.
#
# Override build lokal: ALLOW_HIGHER_MINOS=1 mengubah kegagalan minos menjadi peringatan.
# Arsitektur yang bukan arm64 tetap gagal. Override ditolak bila CI=true (GitHub Actions
# selalu mengatur CI=true), sehingga workflow rilis tidak bisa melonggarkan gerbang.
set -euo pipefail

GATE_MAX_MINOS="14.0"

TARGET="${1:?Pakai: check_minos.sh <bundle-atau-folder> [batas-minos]}"
MAX_MINOS="${2:-$GATE_MAX_MINOS}"

WARN_ONLY=0
if [[ "${ALLOW_HIGHER_MINOS:-}" == "1" ]]; then
    if [[ "${CI:-}" == "true" ]]; then
        echo "GAGAL: ALLOW_HIGHER_MINOS tidak boleh dipakai di CI"
        exit 1
    fi
    WARN_ONLY=1
fi

# Benar bila versi $1 <= $2 (format x.y atau x.y.z).
version_le() {
    [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | sed -n 1p)" == "$1" ]]
}

failures=0
warnings=0
checked=0

# Satu temuan minos: GAGAL, atau PERINGATAN bila override lokal aktif.
minos_problem() {
    if (( WARN_ONLY )); then
        echo "PERINGATAN (ALLOW_HIGHER_MINOS=1): $1"
        warnings=$((warnings + 1))
    else
        echo "GAGAL: $1"
        failures=$((failures + 1))
    fi
}

while IFS= read -r -d '' file; do
    case "$(file -b "$file")" in
        *Mach-O*) ;;
        *) continue ;;
    esac
    checked=$((checked + 1))
    rel="${file#"$TARGET"/}"

    archs="$(lipo -archs "$file" 2>/dev/null || true)"
    if [[ "$archs" != "arm64" ]]; then
        # Arsitektur tidak pernah dilonggarkan oleh override.
        echo "GAGAL: $rel arsitektur '${archs:-tidak diketahui}' (harus arm64)"
        failures=$((failures + 1))
        continue
    fi

    minos="$(otool -arch arm64 -l "$file" | awk '
        $1 == "cmd" && ($2 == "LC_BUILD_VERSION" || $2 == "LC_VERSION_MIN_MACOSX") { want = 1; next }
        want && ($1 == "minos" || $1 == "version") && !found { print $2; found = 1 }')"

    if [[ -z "$minos" ]]; then
        minos_problem "$rel tidak punya load command minos"
    elif ! version_le "$minos" "$MAX_MINOS"; then
        minos_problem "$rel minos $minos (batas $MAX_MINOS)"
    fi
done < <(find "$TARGET" -type f -print0)

echo "check_minos: $checked Mach-O diperiksa, batas $MAX_MINOS, gagal $failures, peringatan $warnings"
if (( WARN_ONLY )); then
    echo "check_minos: mode ALLOW_HIGHER_MINOS=1 (build lokal). Jangan dipakai untuk rilis."
fi
if (( checked == 0 )); then
    echo "GAGAL: tidak ada Mach-O di $TARGET"
    exit 1
fi
if (( failures > 0 )); then
    exit 1
fi
