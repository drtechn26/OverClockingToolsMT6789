#!/system/bin/sh
# Environment helper & binary auto-detection for OverclockingTools sandbox

STEPSOURCE_DIR=$(cd "$(dirname "$0")" && pwd)
if [ -z "${ROOT_DIR:-}" ]; then
    case "$STEPSOURCE_DIR" in
        */Making/stepsource) ROOT_DIR=${STEPSOURCE_DIR%/Making/stepsource} ;;
        */Making/generate*)  ROOT_DIR=${STEPSOURCE_DIR%/Making/generate*} ;;
        *)                   ROOT_DIR=$(cd "$STEPSOURCE_DIR/../.." && pwd) ;;
    esac
fi

export ROOT_DIR
export PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
export PATH="$PREFIX/bin:/data/drtechn/tools:$PATH"
export LD_LIBRARY_PATH="$PREFIX/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

BB_BIN=""
for cand in \
    "$PREFIX/bin/busybox" \
    "/data/drtechn/tools/busybox" \
    "/data/adb/ksu/bin/busybox" \
    "/data/adb/magisk/busybox" \
    "/data/adb/ap/bin/busybox"
do
    if [ -x "$cand" ] && "$cand" true >/dev/null 2>&1; then
        BB_BIN="$cand"
        break
    fi
done

if command -v awk >/dev/null 2>&1 && awk 'BEGIN{exit 0}' >/dev/null 2>&1; then
    AWK_BIN="awk"
elif [ -n "$BB_BIN" ]; then
    AWK_BIN="$BB_BIN awk"
else
    echo "[ERROR] awk binary not found or not executable." >&2
    exit 1
fi

if command -v od >/dev/null 2>&1 && printf 'A' | od -An -tx1 >/dev/null 2>&1; then
    OD_BIN="od"
elif [ -n "$BB_BIN" ]; then
    OD_BIN="$BB_BIN od"
else
    echo "[ERROR] od binary not found or not executable." >&2
    exit 1
fi

if command -v dd >/dev/null 2>&1 && dd if=/dev/null of=/dev/null bs=1 count=0 >/dev/null 2>&1; then
    DD_BIN="dd"
elif [ -n "$BB_BIN" ]; then
    DD_BIN="$BB_BIN dd"
else
    echo "[ERROR] dd binary not found or not executable." >&2
    exit 1
fi

DTC_BIN=""
for cand in "$(command -v dtc 2>/dev/null || true)" "/data/drtechn/tools/dtc" "$PREFIX/bin/dtc"; do
    if [ -n "$cand" ] && [ -x "$cand" ]; then
        DTC_BIN="$cand"
        break
    fi
done

MAGISKBOOT_BIN=""
for cand in "$(command -v magiskboot 2>/dev/null || true)" "/data/drtechn/tools/magiskboot" "$PREFIX/bin/magiskboot"; do
    if [ -n "$cand" ] && [ -x "$cand" ]; then
        MAGISKBOOT_BIN="$cand"
        break
    fi
done

ZIP_MODE=""
ZIP_BIN=""
if command -v zip >/dev/null 2>&1 && zip -v >/dev/null 2>&1; then
    ZIP_MODE="zip"
    ZIP_BIN="zip"
elif command -v 7za >/dev/null 2>&1 && 7za >/dev/null 2>&1; then
    ZIP_MODE="7za"
    ZIP_BIN="7za"
elif [ -x "/data/drtechn/tools/7za" ] && /data/drtechn/tools/7za >/dev/null 2>&1; then
    ZIP_MODE="7za"
    ZIP_BIN="/data/drtechn/tools/7za"
elif command -v python3 >/dev/null 2>&1; then
    ZIP_MODE="python3"
    ZIP_BIN="python3"
fi

UNZIP_BIN=""
if command -v unzip >/dev/null 2>&1 && unzip -v >/dev/null 2>&1; then
    UNZIP_BIN="unzip"
elif [ -n "$BB_BIN" ]; then
    UNZIP_BIN="$BB_BIN unzip"
fi

export BB_BIN AWK_BIN OD_BIN DD_BIN DTC_BIN MAGISKBOOT_BIN ZIP_MODE ZIP_BIN UNZIP_BIN

# Convert 32-bit unsigned integer to 4 little-endian octal escapes for printf '%b'
pack_u32_le_octal() {
    v=$1
    printf '\\0%03o\\0%03o\\0%03o\\0%03o' \
        "$(( v & 255 ))" \
        "$(( (v >> 8) & 255 ))" \
        "$(( (v >> 16) & 255 ))" \
        "$(( (v >> 24) & 255 ))"
}

format_u32_le_hex() {
    v=$1
    printf "%02X %02X %02X %02X" \
        "$(( v & 255 ))" \
        "$(( (v >> 8) & 255 ))" \
        "$(( (v >> 16) & 255 ))" \
        "$(( (v >> 24) & 255 ))"
}

parse_opp_index() {
    raw="$1"
    raw=${raw#opp}
    raw=${raw#OPP}
    case "$raw" in
        ""|*[!0-9]*) return 1 ;;
    esac
    # Strip leading zeros so 08/09 are not parsed as octal by shell arithmetic
    while [ "${#raw}" -gt 1 ] && [ "${raw#0}" != "$raw" ]; do
        raw=${raw#0}
    done
    if [ "$raw" -lt 0 ] || [ "$raw" -gt 44 ]; then
        return 1
    fi
    echo "$raw"
}
