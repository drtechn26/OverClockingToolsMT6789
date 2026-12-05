#!/system/bin/sh
# Fetch (dump) mtk_gpufreq_mt6789.ko from device into source/mtkgpu/ if missing
# Usage:
#   sh dump_ko.sh                    -> Check source/mtkgpu/mtk_gpufreq_mt6789.ko; dump via root if missing
#   sh dump_ko.sh --force            -> Force re-dump mtk_gpufreq_mt6789.ko from device
#   sh dump_ko.sh <out_ko> [--force] -> Save to a custom target path

set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/../.." && pwd)
export ROOT_DIR
. "$SCRIPT_DIR/env.sh"

DEFAULT_KO="$ROOT_DIR/source/mtkgpu/mtk_gpufreq_mt6789.ko"
OUT_KO="$DEFAULT_KO"
FORCE_DUMP=0
SET_CUSTOM=0

show_help() {
    echo "Usage:"
    echo "  sh dump_ko.sh                    -> Dump mtk_gpufreq_mt6789.ko to source/mtkgpu/ if missing"
    echo "  sh dump_ko.sh --force            -> Force re-dump mtk_gpufreq_mt6789.ko from device"
    echo "  sh dump_ko.sh <out_ko> [--force] -> Dump to a custom output file path"
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        -h|--help|help)
            show_help
            exit 0
            ;;
        -f|--force|force)
            FORCE_DUMP=1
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
            if [ "$SET_CUSTOM" -eq 0 ]; then
                [ -n "$1" ] || { echo "[ERROR] Output KO path cannot be empty."; exit 1; }
                OUT_KO="$1"
                SET_CUSTOM=1
                shift
            else
                echo "[ERROR] Too many arguments: $1"
                exit 1
            fi
            ;;
    esac
done

if [ "$#" -gt 0 ]; then
    if [ "$SET_CUSTOM" -eq 0 ] && [ "$#" -eq 1 ]; then
        [ -n "$1" ] || { echo "[ERROR] Output KO path cannot be empty."; exit 1; }
        OUT_KO="$1"
    else
        echo "[ERROR] Too many arguments."
        exit 1
    fi
fi

case "$OUT_KO" in
    */) echo "[ERROR] Target KO cannot be a directory: $OUT_KO"; exit 1 ;;
esac
if [ -d "$OUT_KO" ] || { [ -e "$OUT_KO" ] && [ ! -f "$OUT_KO" ]; }; then
    echo "[ERROR] Target KO is not a regular file: $OUT_KO"
    exit 1
fi
ko_parent=$(dirname -- "$OUT_KO")
if [ -e "$ko_parent" ] && [ ! -d "$ko_parent" ]; then
    echo "[ERROR] Target parent path is not a directory: $ko_parent"
    exit 1
fi

TMP_KO=""
cleanup() {
    [ -z "${TMP_KO:-}" ] || rm -f -- "$TMP_KO"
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

echo "========================================="
echo " Dump GPU Module (mtk_gpufreq_mt6789.ko)"
echo "========================================="

if [ "$FORCE_DUMP" -eq 0 ] && [ -f "$OUT_KO" ] && [ -s "$OUT_KO" ]; then
    echo "[SKIP] KO file already exists: $OUT_KO ($(wc -c < "$OUT_KO" | tr -d ' ') bytes)"
    exit 0
fi

mkdir -p -- "$ko_parent"
ABS_OUT=$(resolve_abs_path "$OUT_KO")
TMP_KO="${ABS_OUT}.kotmp.$$"
rm -f -- "$TMP_KO"

sq_tmp=$(printf '%s' "$TMP_KO" | sed "s/'/'\\\\''/g")

copy_cmd='
PATH="/system/bin:/system/xbin:/data/drtechn/tools:/data/data/com.termux/files/usr/bin:$PATH"
tmp_out='"'$sq_tmp'"'
trap '\''rm -f -- "$tmp_out"; exit 130'\'' INT TERM HUP
src=""
for cand in \
    /vendor_dlkm/lib/modules/mtk_gpufreq_mt6789.ko \
    /vendor/lib/modules/mtk_gpufreq_mt6789.ko \
    /system/vendor/lib/modules/mtk_gpufreq_mt6789.ko
do
    if [ -f "$cand" ] && [ -s "$cand" ]; then
        src="$cand"
        break
    fi
done
if [ -z "$src" ]; then
    echo "[ERROR] mtk_gpufreq_mt6789.ko not found in /vendor_dlkm or /vendor/lib/modules." >&2
    exit 1
fi
echo "[INFO] KO source : $src"
cp -f -- "$src" "$tmp_out" || { rm -f -- "$tmp_out"; exit 1; }
chmod 0664 "$tmp_out" 2>/dev/null || true
'

if [ "$(id -u 2>/dev/null || echo 1000)" -eq 0 ]; then
    sh -c "$copy_cmd"
elif command -v sudo >/dev/null 2>&1; then
    sudo sh -c "$copy_cmd"
elif command -v su >/dev/null 2>&1; then
    su -c "$copy_cmd"
else
    echo "[ERROR] Root access (sudo/su) is required to copy mtk_gpufreq_mt6789.ko from /vendor_dlkm."
    exit 1
fi

[ -f "$TMP_KO" ] && [ -s "$TMP_KO" ] || { rm -f -- "$TMP_KO"; echo "[ERROR] Dumped mtk_gpufreq_mt6789.ko is empty or failed."; exit 1; }

# Quick ELF magic check
set -- $($OD_BIN -A n -t x1 -N 4 "$TMP_KO")
if [ "${1:-}" != "7f" ] || [ "${2:-}" != "45" ] || [ "${3:-}" != "4c" ] || [ "${4:-}" != "46" ]; then
    echo "[ERROR] Dumped file is not a valid ELF module: $TMP_KO"
    exit 1
fi

mv -f -- "$TMP_KO" "$ABS_OUT"
TMP_KO=""
chmod 0664 "$ABS_OUT" 2>/dev/null || true

echo "[OK] Dump completed: $ABS_OUT ($(wc -c < "$ABS_OUT" | tr -d ' ') bytes)"
sh "$SCRIPT_DIR/patch_45opp_ko.sh" verify "$ABS_OUT" | head -n 6
