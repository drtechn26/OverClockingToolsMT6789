#!/system/bin/sh
# Manual helper: compile dtb.dts -> dtb and repack vendor_boot.img in this directory
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/../../.." && pwd)
export ROOT_DIR
. "$ROOT_DIR/Making/stepsource/env.sh"

IN_DTS="${1:-$SCRIPT_DIR/dtb.dts}"
SRC_VB_IMG="$ROOT_DIR/source/vendor_boot/vendor_boot.img"
SRC_RAMDISK="$ROOT_DIR/source/vendor_boot/ramdisk.cpio"

[ -n "$DTC_BIN" ]        || { echo "[ERROR] dtc binary not found."; exit 1; }
[ -n "$MAGISKBOOT_BIN" ] || { echo "[ERROR] magiskboot binary not found."; exit 1; }
[ -n "$IN_DTS" ]         || { echo "[ERROR] DTS path cannot be empty."; exit 1; }
[ -f "$IN_DTS" ] && [ -s "$IN_DTS" ] || { echo "[ERROR] DTS file not found or empty: $IN_DTS"; exit 1; }

if [ ! -s "$SRC_VB_IMG" ]; then
    sh "$ROOT_DIR/Making/stepsource/unpack_vendor_boot.sh"
fi

[ -s "$SRC_VB_IMG" ] || { echo "[ERROR] vendor_boot.img not found: $SRC_VB_IMG"; exit 1; }

cp -f -- "$SRC_VB_IMG" "$SCRIPT_DIR/vendor_boot.img"
if [ -s "$SRC_RAMDISK" ]; then
    cp -f -- "$SRC_RAMDISK" "$SCRIPT_DIR/ramdisk.cpio"
else
    rm -f -- "$SCRIPT_DIR/ramdisk.cpio"
    (cd "$SCRIPT_DIR" && "$MAGISKBOOT_BIN" unpack vendor_boot.img >/dev/null) || {
        echo "[ERROR] Failed to unpack vendor_boot.img to extract ramdisk."
        exit 1
    }
fi

"$DTC_BIN" -q -I dts -O dtb -o "$SCRIPT_DIR/dtb" "$IN_DTS"
[ -s "$SCRIPT_DIR/dtb" ] || { echo "[ERROR] Compiled DTB is empty."; exit 1; }

rm -f -- "$SCRIPT_DIR/new-boot.img"
(cd "$SCRIPT_DIR" && "$MAGISKBOOT_BIN" repack vendor_boot.img)
[ -s "$SCRIPT_DIR/new-boot.img" ] || { echo "[ERROR] magiskboot repack failed to produce new-boot.img"; exit 1; }
echo "[OK] Repack completed: $SCRIPT_DIR/new-boot.img"
