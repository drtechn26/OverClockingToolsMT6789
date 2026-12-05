#!/system/bin/sh
# Main entrypoint for OverclockingTools Sandbox (MT6789)
# Usage:
#   sh generate.sh 1opp       -> Build 1OPP ZIP from Making/conf/1opp.conf
#   sh generate.sh 45opp      -> Build 45OPP ZIP from Making/conf/45opp.conf
#   sh generate.sh all        -> Build both 1OPP and 45OPP
#   sh generate.sh verify     -> Show active configs and source OPP tables
#   sh generate.sh dump       -> Re-dump 45opp.conf & 45opp_dts.conf from source/
#   sh generate.sh unpack     -> Unpack vendor_boot.img (auto-dd if missing) -> dtb & dtb.dts
#   sh generate.sh dd-vb      -> Force dd dump of vendor_boot from active slot + unpack & decompile
#   sh generate.sh dump-ko    -> Fetch mtk_gpufreq_mt6789.ko from device to source/mtkgpu/
#   sh generate.sh            -> Interactive menu

set -eu

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)
export ROOT_DIR
. "$ROOT_DIR/Making/stepsource/env.sh"

BUILD_SH="$ROOT_DIR/Making/generate/build.sh"
CONF_DIR="$ROOT_DIR/Making/conf"
STEP_DIR="$ROOT_DIR/Making/stepsource"

show_verify() {
    echo "=== 1OPP Config (Making/conf/1opp.conf) ==="
    grep -v '^[[:space:]]*#' "$CONF_DIR/1opp.conf" | grep -v '^[[:space:]]*$' || true
    echo "--- 1OPP Naming (Making/conf/1opp_name.conf) ---"
    grep -E '^(TAG|NAME_TEMPLATE|OVERWRITE|SEPARATE_DTS_CONF)=' "$CONF_DIR/1opp_name.conf" || true
    echo ""
    echo "=== 45OPP Config (Making/conf/45opp.conf - top 5 & bottom 3) ==="
    grep -v '^[[:space:]]*#' "$CONF_DIR/45opp.conf" | grep -v '^[[:space:]]*$' | head -n 5 || true
    echo "..."
    grep -v '^[[:space:]]*#' "$CONF_DIR/45opp.conf" | grep -v '^[[:space:]]*$' | tail -n 3 || true
    echo "--- 45OPP Naming (Making/conf/45opp_name.conf) ---"
    grep -E '^(TAG|NAME_TEMPLATE|OVERWRITE|SEPARATE_DTS_CONF)=' "$CONF_DIR/45opp_name.conf" || true
    echo ""
    echo "=== Source KO (top 5) ==="
    if [ -s "$ROOT_DIR/source/mtkgpu/mtk_gpufreq_mt6789.ko" ]; then
        sh "$STEP_DIR/patch_45opp_ko.sh" verify "$ROOT_DIR/source/mtkgpu/mtk_gpufreq_mt6789.ko" | head -n 6
    else
        echo "[INFO] source/mtkgpu/mtk_gpufreq_mt6789.ko not found. Run: sh generate.sh dump-ko"
    fi
    echo "=== Source DTB (top 5) ==="
    if [ -s "$ROOT_DIR/source/vendor_boot/dtb.dts" ]; then
        sh "$STEP_DIR/patch_45opp_dts.sh" verify "$ROOT_DIR/source/vendor_boot/dtb.dts" | head -n 6
    else
        echo "[INFO] source/vendor_boot/dtb.dts not found. Run: sh generate.sh unpack"
    fi
}

run_dump() {
    if [ ! -s "$ROOT_DIR/source/mtkgpu/mtk_gpufreq_mt6789.ko" ]; then
        sh "$STEP_DIR/dump_ko.sh"
    fi
    if [ ! -s "$ROOT_DIR/source/vendor_boot/dtb.dts" ]; then
        sh "$STEP_DIR/unpack_vendor_boot.sh"
    fi
    sh "$STEP_DIR/patch_45opp_ko.sh" dump "$ROOT_DIR/source/mtkgpu/mtk_gpufreq_mt6789.ko" "$CONF_DIR/45opp.conf"
    sh "$STEP_DIR/patch_45opp_dts.sh" dump "$ROOT_DIR/source/vendor_boot/dtb.dts" "$CONF_DIR/45opp_dts.conf"
}

case "${1:-}" in
    1|1opp|one)
        sh "$BUILD_SH" 1opp
        ;;
    45|45opp|allopp)
        sh "$BUILD_SH" 45opp
        ;;
    all|both)
        sh "$BUILD_SH" 1opp
        sh "$BUILD_SH" 45opp
        ;;
    verify|check)
        show_verify
        ;;
    dump)
        run_dump
        ;;
    unpack|unpack-vb|vendor_boot)
        shift
        sh "$STEP_DIR/unpack_vendor_boot.sh" "$@"
        ;;
    dd-vb|dump-vb|dd-vendor-boot)
        shift
        sh "$STEP_DIR/unpack_vendor_boot.sh" --dd "$@"
        ;;
    dump-ko|ko)
        shift
        sh "$STEP_DIR/dump_ko.sh" "$@"
        ;;
    -h|--help|help)
        echo "Usage:"
        echo "  sh generate.sh 1opp       -> Build 1OPP ZIP"
        echo "  sh generate.sh 45opp      -> Build 45OPP ZIP"
        echo "  sh generate.sh all        -> Build 1OPP + 45OPP"
        echo "  sh generate.sh verify     -> Inspect configs & source"
        echo "  sh generate.sh dump       -> Re-dump 45OPP configs from source"
        echo "  sh generate.sh unpack     -> Unpack vendor_boot.img (auto-dd if missing) -> dtb & dtb.dts"
        echo "  sh generate.sh dd-vb      -> Force dd dump vendor_boot from active slot + unpack & decompile"
        echo "  sh generate.sh dump-ko    -> Fetch mtk_gpufreq_mt6789.ko from device to source/mtkgpu/"
        ;;
    "")
        echo "========================================"
        echo "  OverclockingTools MT6789 Sandbox"
        echo "========================================"
        echo "1) Generate 1OPP  (Making/conf/1opp.conf)"
        echo "2) Generate 45OPP (Making/conf/45opp.conf)"
        echo "3) Generate 1OPP + 45OPP"
        echo "4) Check Config & Source"
        echo "5) Re-dump 45opp.conf from source"
        echo "6) Unpack vendor_boot -> dtb & dtb.dts (auto-dd if missing)"
        echo "7) Force dd vendor_boot from active slot + unpack"
        echo "8) Fetch mtk_gpufreq_mt6789.ko from device to source/mtkgpu/"
        echo "0) Exit"
        printf "Select [1/2/3/4/5/6/7/8/0]: "
        if ! read -r choice; then
            echo ""
            exit 0
        fi
        case "$choice" in
            1) sh "$BUILD_SH" 1opp ;;
            2) sh "$BUILD_SH" 45opp ;;
            3) sh "$BUILD_SH" 1opp && sh "$BUILD_SH" 45opp ;;
            4) show_verify ;;
            5) run_dump ;;
            6) sh "$STEP_DIR/unpack_vendor_boot.sh" ;;
            7) sh "$STEP_DIR/unpack_vendor_boot.sh" --dd ;;
            8) sh "$STEP_DIR/dump_ko.sh" ;;
            0) exit 0 ;;
            *) echo "[ERROR] Invalid selection: $choice"; exit 1 ;;
        esac
        ;;
    *)
        echo "[ERROR] Unknown argument: $1"
        echo "Run: sh generate.sh --help"
        exit 1
        ;;
esac
