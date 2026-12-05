#!/system/bin/sh
# Dump (dd if missing), unpack vendor_boot.img (dtb & ramdisk.cpio), and decompile dtb -> dtb.dts
# Usage:
#   sh unpack_vendor_boot.sh                    -> Use source/vendor_boot/vendor_boot.img (or auto-dd if missing)
#   sh unpack_vendor_boot.sh --dd               -> Force re-dump (dd) from active vendor_boot partition
#   sh unpack_vendor_boot.sh --dd-only [img]    -> Dump (dd) vendor_boot partition only without unpacking
#   sh unpack_vendor_boot.sh <img_file> [out]   -> Unpack & decompile a custom vendor_boot.img file

set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/../.." && pwd)
export ROOT_DIR
. "$SCRIPT_DIR/env.sh"

DEFAULT_DIR="$ROOT_DIR/source/vendor_boot"
DEFAULT_IMG="$DEFAULT_DIR/vendor_boot.img"

FORCE_DD=0
DD_ONLY=0
CUSTOM_MODE=0
IMG_PATH="$DEFAULT_IMG"
OUT_DIR="$DEFAULT_DIR"

show_help() {
    echo "Usage:"
    echo "  sh unpack_vendor_boot.sh                  -> Dump (dd) if missing, unpack, decompile dtb -> dtb.dts"
    echo "  sh unpack_vendor_boot.sh --dd             -> Force re-dump (dd) from active vendor_boot partition"
    echo "  sh unpack_vendor_boot.sh --dd-only [img]  -> Only dump (dd) vendor_boot partition to target file"
    echo "  sh unpack_vendor_boot.sh <img_path> [out] -> Unpack & decompile from a custom vendor_boot.img"
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        -h|--help|help)
            show_help
            exit 0
            ;;
        --dd|dump|-f|--force-dd)
            FORCE_DD=1
            shift
            ;;
        --dd-only|dd-only)
            FORCE_DD=1
            DD_ONLY=1
            shift
            ;;
        --)
            shift
            break
            ;;
        -*)
            echo "[ERROR] Unknown option: $1"
            show_help
            exit 1
            ;;
        *)
            break
            ;;
    esac
done

if [ "$#" -ge 1 ]; then
    [ -n "$1" ] || { echo "[ERROR] vendor_boot.img path cannot be empty."; exit 1; }
    IMG_PATH="$1"
    [ "$FORCE_DD" -eq 0 ] && CUSTOM_MODE=1
    if [ "$#" -eq 1 ]; then
        case "$IMG_PATH" in
            */) echo "[ERROR] vendor_boot.img path cannot be a directory: $IMG_PATH"; exit 1 ;;
        esac
        OUT_DIR=$(dirname -- "$IMG_PATH")
    elif [ "$#" -eq 2 ]; then
        if [ "$DD_ONLY" -eq 1 ]; then
            echo "[ERROR] Too many arguments for --dd-only."
            exit 1
        fi
        [ -n "$2" ] || { echo "[ERROR] Output directory cannot be empty."; exit 1; }
        OUT_DIR="$2"
    else
        echo "[ERROR] Too many arguments."
        exit 1
    fi
fi

case "$IMG_PATH" in
    */) echo "[ERROR] Target vendor_boot.img cannot be a directory: $IMG_PATH"; exit 1 ;;
esac
if [ -d "$IMG_PATH" ]; then
    echo "[ERROR] Target is a directory, not a regular file: $IMG_PATH"
    exit 1
fi
if [ -e "$IMG_PATH" ] && [ ! -f "$IMG_PATH" ]; then
    echo "[ERROR] Target is not a regular file: $IMG_PATH"
    exit 1
fi
img_parent=$(dirname -- "$IMG_PATH")
if [ -e "$img_parent" ] && [ ! -d "$img_parent" ]; then
    echo "[ERROR] Target parent path is not a directory: $img_parent"
    exit 1
fi
if [ "$DD_ONLY" -eq 0 ] && [ -e "$OUT_DIR" ] && [ ! -d "$OUT_DIR" ]; then
    echo "[ERROR] Output path is not a directory: $OUT_DIR"
    exit 1
fi

if [ "$DD_ONLY" -eq 0 ]; then
    [ -n "$MAGISKBOOT_BIN" ] || { echo "[ERROR] magiskboot binary not found."; exit 1; }
    [ -n "$DTC_BIN" ]        || { echo "[ERROR] dtc binary not found."; exit 1; }
fi

WORK_DIR=""
TMP_DD_IMG=""
cleanup() {
    [ -z "${WORK_DIR:-}" ] || rm -rf -- "$WORK_DIR"
    [ -z "${TMP_DD_IMG:-}" ] || rm -f -- "$TMP_DD_IMG"
}
on_signal() {
    cleanup
    trap - EXIT INT TERM
    exit 130
}
trap cleanup EXIT
trap on_signal INT TERM

resolve_abs_path() {
    p="$1"
    d=$(cd -- "$(dirname -- "$p")" && pwd)
    b=$(basename -- "$p")
    if [ "$d" = "/" ]; then
        echo "/$b"
    else
        echo "$d/$b"
    fi
}

dump_vendor_boot_dd() {
    mkdir -p -- "$(dirname -- "$1")"
    dest_img=$(resolve_abs_path "$1")
    tmp_img="${dest_img}.ddtmp.$$"
    TMP_DD_IMG="$tmp_img"
    rm -f -- "$tmp_img"

    sq_tmp=$(printf '%s' "$tmp_img" | sed "s/'/'\\\\''/g")

    dd_cmd='
    PATH="/system/bin:/system/xbin:/data/drtechn/tools:/data/data/com.termux/files/usr/bin:$PATH"
    tmp_out='"'$sq_tmp'"'
    trap '\''rm -f -- "$tmp_out"; exit 130'\'' INT TERM HUP
    slot=$(getprop ro.boot.slot_suffix 2>/dev/null || true)
    if [ -z "$slot" ] && [ -r /proc/cmdline ]; then
        slot=$(sed -n "s/.*androidboot\.slot_suffix=\([^ ]*\).*/\1/p" /proc/cmdline 2>/dev/null || true)
    fi
    blk=""
    for dir in /dev/block/by-name /dev/block/bootdevice/by-name /dev/block/platform/*/by-name /dev/block/platform/soc/*/by-name /dev/block/platform/*/*/by-name; do
        for name in "vendor_boot${slot}" "vendor_boot"; do
            if [ -e "$dir/$name" ]; then
                blk="$dir/$name"
                break 2
            fi
        done
    done
    if [ -z "$blk" ]; then
        echo "[ERROR] Partition vendor_boot${slot} not found under /dev/block." >&2
        exit 1
    fi
    echo "[INFO] Active slot : ${slot:-non-A/B}"
    echo "[INFO] Partition   : $blk"
    echo "[INFO] Dump (dd)  -> $tmp_out"
    dd if="$blk" of="$tmp_out" bs=4096 || { rm -f -- "$tmp_out"; exit 1; }
    chmod 0664 "$tmp_out" 2>/dev/null || true
    '

    if [ "$(id -u 2>/dev/null || echo 1000)" -eq 0 ]; then
        sh -c "$dd_cmd"
    elif command -v sudo >/dev/null 2>&1; then
        sudo sh -c "$dd_cmd"
    elif command -v su >/dev/null 2>&1; then
        su -c "$dd_cmd"
    else
        echo "[ERROR] Root access (sudo/su) is required to dd vendor_boot partition."
        exit 1
    fi

    [ -f "$tmp_img" ] && [ -s "$tmp_img" ] || { rm -f -- "$tmp_img"; echo "[ERROR] dd vendor_boot output is empty or failed."; exit 1; }
    mv -f -- "$tmp_img" "$dest_img"
    TMP_DD_IMG=""
    [ -f "$dest_img" ] && [ -s "$dest_img" ] || { echo "[ERROR] Dumped vendor_boot file is invalid: $dest_img"; exit 1; }
    chmod 0664 "$dest_img" 2>/dev/null || true
    echo "[OK] vendor_boot.img dump completed: $dest_img ($(wc -c < "$dest_img" | tr -d ' ') bytes)"
}

echo "========================================="
echo " Unpack & Decompile vendor_boot"
echo "========================================="

if [ "$FORCE_DD" -eq 1 ]; then
    echo "[1/3] Force dump (dd) from active partition..."
    dump_vendor_boot_dd "$IMG_PATH"
    if [ "$DD_ONLY" -eq 1 ]; then
        echo "========================================="
        echo "[DONE] vendor_boot.img dump completed."
        echo "========================================="
        exit 0
    fi
elif [ ! -e "$IMG_PATH" ] || [ ! -s "$IMG_PATH" ]; then
    if [ "$CUSTOM_MODE" -eq 1 ]; then
        echo "[ERROR] vendor_boot.img not found or empty: $IMG_PATH"
        exit 1
    fi
    echo "[1/3] vendor_boot.img not found, running dump (dd)..."
    dump_vendor_boot_dd "$IMG_PATH"
else
    if [ ! -f "$IMG_PATH" ]; then
        echo "[ERROR] Path is not a regular file: $IMG_PATH"
        exit 1
    fi
    echo "[1/3] vendor_boot.img already exists: $IMG_PATH (skipping dd)"
fi

if [ ! -f "$IMG_PATH" ] || [ ! -s "$IMG_PATH" ]; then
    echo "[ERROR] vendor_boot.img is invalid or empty: $IMG_PATH"
    exit 1
fi

mkdir -p -- "$OUT_DIR"
ABS_IMG=$(resolve_abs_path "$IMG_PATH")
ABS_OUT=$(cd -- "$OUT_DIR" && pwd)

WORK_DIR="$ROOT_DIR/Making/generate/vendor_boot/work_unpack_$$"
mkdir -p -- "$WORK_DIR"

echo "[2/3] Unpacking vendor_boot.img..."
(cd -- "$WORK_DIR" && "$MAGISKBOOT_BIN" unpack "$ABS_IMG") || {
    echo "[ERROR] Failed to unpack vendor_boot.img: $ABS_IMG"
    exit 1
}

DTB_WORK=""
if [ -s "$WORK_DIR/dtb" ]; then
    DTB_WORK="$WORK_DIR/dtb"
elif [ -s "$WORK_DIR/kernel_dtb" ]; then
    DTB_WORK="$WORK_DIR/kernel_dtb"
fi
[ -n "$DTB_WORK" ] || { echo "[ERROR] dtb not found after unpacking vendor_boot.img."; exit 1; }

echo "[3/3] Decompiling dtb -> dtb.dts..."
"$DTC_BIN" -q -I dtb -O dts -o "$WORK_DIR/dtb.dts" "$DTB_WORK" || {
    echo "[ERROR] Failed to decompile dtb to dtb.dts."
    exit 1
}
[ -s "$WORK_DIR/dtb.dts" ] || { echo "[ERROR] Decompiled dtb.dts is empty."; exit 1; }

cp -f -- "$DTB_WORK" "$ABS_OUT/dtb"
cp -f -- "$WORK_DIR/dtb.dts" "$ABS_OUT/dtb.dts"
if [ -s "$WORK_DIR/ramdisk.cpio" ]; then
    cp -f -- "$WORK_DIR/ramdisk.cpio" "$ABS_OUT/ramdisk.cpio"
fi

echo "========================================="
echo "[DONE] Output in: $ABS_OUT"
echo "  - vendor_boot.img : $(wc -c < "$ABS_IMG" | tr -d ' ') bytes"
echo "  - dtb             : $(wc -c < "$ABS_OUT/dtb" | tr -d ' ') bytes"
if [ -s "$ABS_OUT/ramdisk.cpio" ]; then
    echo "  - ramdisk.cpio    : $(wc -c < "$ABS_OUT/ramdisk.cpio" | tr -d ' ') bytes"
fi
echo "  - dtb.dts         : $(wc -c < "$ABS_OUT/dtb.dts" | tr -d ' ') bytes"
echo "========================================="
