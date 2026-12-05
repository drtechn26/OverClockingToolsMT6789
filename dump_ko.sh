#!/system/bin/sh
# Shortcut to fetch (dump) mtk_gpufreq_mt6789.ko from device into source/mtkgpu/
ROOT_DIR=$(cd "$(dirname "$0")" && pwd)
exec sh "$ROOT_DIR/Making/stepsource/dump_ko.sh" "$@"
