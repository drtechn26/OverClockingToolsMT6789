#!/system/bin/sh
# Shortcut to unpack vendor_boot.img (auto-dd from partition if missing) -> dtb, ramdisk.cpio, dtb.dts
ROOT_DIR=$(cd "$(dirname "$0")" && pwd)
exec sh "$ROOT_DIR/Making/stepsource/unpack_vendor_boot.sh" "$@"
