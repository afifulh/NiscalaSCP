#!/usr/bin/env bash
# Gagal bila ada Mach-O di dalam bundle yang bukan arm64 atau minos-nya melebihi GATE_MAX_MINOS.
# Pakai: scripts/check_minos.sh <NiscalaSCP.app> [batas-minos]
#
# GATE_MAX_MINOS adalah konstanta, tidak dibaca dari lingkungan. Argumen kedua hanya untuk tes.
# Tidak ada override: gerbang sama untuk CI dan build lokal di macOS mana pun.
set -euo pipefail

GATE_MAX_MINOS="26.0"

TARGET="${1:?Pakai: check_minos.sh <bundle-atau-folder> [batas-minos]}"
MAX_MINOS="${2:-$GATE_MAX_MINOS}"

failures=0
checked=0

# Benar bila versi $1 <= $2 (format x.y atau x.y.z).
version_le() {
    [[ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | sed -n 1p)" == "$1" ]]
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
        echo "GAGAL: $rel arsitektur '${archs:-tidak diketahui}' (harus arm64)"
        failures=$((failures + 1))
        continue
    fi

    minos="$(otool -arch arm64 -l "$file" | awk '
        $1 == "cmd" && ($2 == "LC_BUILD_VERSION" || $2 == "LC_VERSION_MIN_MACOSX") { want = 1; next }
        want && ($1 == "minos" || $1 == "version") && !found { print $2; found = 1 }')"

    if [[ -z "$minos" ]]; then
        echo "GAGAL: $rel tidak punya load command minos"
        failures=$((failures + 1))
    elif ! version_le "$minos" "$MAX_MINOS"; then
        echo "GAGAL: $rel minos $minos (batas $MAX_MINOS)"
        failures=$((failures + 1))
    fi
done < <(find "$TARGET" -type f -print0)

echo "check_minos: $checked Mach-O diperiksa, batas $MAX_MINOS, gagal $failures"
if (( checked == 0 )); then
    echo "GAGAL: tidak ada Mach-O di $TARGET"
    exit 1
fi
if (( failures > 0 )); then
    exit 1
fi
