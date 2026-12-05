#!/system/bin/sh
# Manual helper: decompile source/vendor_boot/dtb -> dtb.dts
# Automatically runs unpack_vendor_boot.sh if source/vendor_boot/dtb is missing.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/../../.." && pwd)
export ROOT_DIR
. "$ROOT_DIR/Making/stepsource/env.sh"

DEFAULT_DTB="$ROOT_DIR/source/vendor_boot/dtb"
IN_DTB="${1:-$DEFAULT_DTB}"
OUT_DTS="${2:-$SCRIPT_DIR/dtb.dts}"

[ -n "$DTC_BIN" ] || { echo "[ERROR] dtc binary not found."; exit 1; }
[ -n "$IN_DTB" ]  || { echo "[ERROR] DTB path cannot be empty."; exit 1; }
[ -n "$OUT_DTS" ] || { echo "[ERROR] Output DTS path cannot be empty."; exit 1; }

case "$OUT_DTS" in
    */) echo "[ERROR] Output DTS path cannot be a directory: $OUT_DTS"; exit 1 ;;
esac
if [ -d "$OUT_DTS" ] || { [ -e "$OUT_DTS" ] && [ ! -f "$OUT_DTS" ]; }; then
    echo "[ERROR] Invalid output DTS path (not a file): $OUT_DTS"
    exit 1
fi

if [ "$IN_DTB" = "$DEFAULT_DTB" ] && [ ! -s "$IN_DTB" ]; then
    echo "[INFO] $IN_DTB not found, running unpack_vendor_boot.sh..."
    sh "$ROOT_DIR/Making/stepsource/unpack_vendor_boot.sh"
fi

[ -f "$IN_DTB" ] && [ -s "$IN_DTB" ] || { echo "[ERROR] DTB file not found or empty: $IN_DTB"; exit 1; }
mkdir -p -- "$(dirname -- "$OUT_DTS")"

"$DTC_BIN" -q -I dtb -O dts -o "$OUT_DTS" "$IN_DTB"
[ -s "$OUT_DTS" ] || { echo "[ERROR] Decompiled DTS output is empty."; exit 1; }
echo "[OK] Decompile completed: $OUT_DTS"
