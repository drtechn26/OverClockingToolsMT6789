#!/system/bin/sh
# End-to-End Sandbox Builder for OverclockingTools MT6789
# Usage:
#   sh build.sh 1opp
#   sh build.sh 45opp

set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT_DIR=$(cd "$SCRIPT_DIR/../.." && pwd)
export ROOT_DIR

. "$ROOT_DIR/Making/stepsource/env.sh"

MODE="${1:-}"
case "$MODE" in
    1opp|45opp) ;;
    *)
        echo "Usage: sh $0 <1opp|45opp>"
        exit 1
        ;;
esac

[ -n "$DTC_BIN" ]        || { echo "[ERROR] dtc binary not found."; exit 1; }
[ -n "$MAGISKBOOT_BIN" ] || { echo "[ERROR] magiskboot binary not found."; exit 1; }
[ -n "$ZIP_MODE" ]       || { echo "[ERROR] zip/7za/python3 tool not found."; exit 1; }

CONF_DIR="$ROOT_DIR/Making/conf"
STEP_DIR="$ROOT_DIR/Making/stepsource"
SRC_KO="$ROOT_DIR/source/mtkgpu/mtk_gpufreq_mt6789.ko"
SRC_VB_DIR="$ROOT_DIR/source/vendor_boot"
SRC_VB_IMG="$SRC_VB_DIR/vendor_boot.img"
SRC_RAMDISK="$SRC_VB_DIR/ramdisk.cpio"
SRC_DTS="$SRC_VB_DIR/dtb.dts"
SRC_AK_DIR="$ROOT_DIR/source/anykernel"

if [ ! -s "$SRC_KO" ]; then
    echo "[INFO] source/mtkgpu/mtk_gpufreq_mt6789.ko not found, dumping from device..."
    sh "$STEP_DIR/dump_ko.sh"
fi
[ -s "$SRC_KO" ] || { echo "[ERROR] Source KO missing: $SRC_KO"; exit 1; }
if [ ! -s "$SRC_VB_IMG" ] || [ ! -s "$SRC_DTS" ] || [ ! -s "$SRC_VB_DIR/dtb" ]; then
    echo "[INFO] Preparing source/vendor_boot (dd if missing, unpack, decompile dtb.dts)..."
    sh "$STEP_DIR/unpack_vendor_boot.sh"
fi
[ -s "$SRC_VB_IMG" ]                    || { echo "[ERROR] Source vendor_boot.img missing: $SRC_VB_IMG"; exit 1; }
[ -d "$SRC_AK_DIR/META-INF" ]           || { echo "[ERROR] AnyKernel META-INF template missing: $SRC_AK_DIR"; exit 1; }
[ -f "$SRC_AK_DIR/anykernel.sh" ]       || { echo "[ERROR] AnyKernel anykernel.sh template missing: $SRC_AK_DIR"; exit 1; }
[ -d "$SRC_AK_DIR/tools" ]              || { echo "[ERROR] AnyKernel tools template missing: $SRC_AK_DIR"; exit 1; }

WORK_VB_DIR="$ROOT_DIR/Making/generate/vendor_boot/work_${MODE}_$$"
STAGING_DIR="$ROOT_DIR/Making/generate/staging_${MODE}_$$"
GEN_KO_DIR="$ROOT_DIR/Making/generate/mtkgpu"
GEN_VB_DIR="$ROOT_DIR/Making/generate/vendor_boot"

cleanup() {
    rm -rf "$WORK_VB_DIR" "$STAGING_DIR"
}
trap cleanup EXIT INT TERM

mkdir -p "$WORK_VB_DIR" "$STAGING_DIR" "$GEN_KO_DIR" "$GEN_VB_DIR"

# Helper: baca key=value dari file config dengan aman (tahan spasi, komentar, CRLF)
read_kv() {
    file="$1"
    target_key="$2"
    $AWK_BIN -v tk="$target_key" '
    {
        sub(/\r$/, "")
        sub(/#.*/, "")
        pos = index($0, "=")
        if (pos == 0) next
        k = substr($0, 1, pos - 1)
        v = substr($0, pos + 1)
        gsub(/^[ \t]+|[ \t]+$/, "", k)
        gsub(/^[ \t]+|[ \t]+$/, "", v)
        if (k == tk) val = v
    }
    END { print val }' "$file"
}

uv_to_mv() {
    $AWK_BIN -v uv="$1" 'BEGIN {
        mv = sprintf("%.3f", uv / 1000.0)
        sub(/0+$/, "", mv)
        sub(/\.$/, "", mv)
        print mv
    }'
}

resolve_zip_path() {
    out_dir="$1"
    name_conf="$2"
    raw_vars="$3"

    mkdir -p "$out_dir"

    tag=$(read_kv "$name_conf" "TAG")
    tpl=$(read_kv "$name_conf" "NAME_TEMPLATE")
    overwrite=$(read_kv "$name_conf" "OVERWRITE")

    [ -n "$tpl" ] || tpl="overclock_gpu_{MODE}_{MHZ}mhz"
    [ -n "$overwrite" ] || overwrite="1"

    under_tag=""
    if [ -n "$tag" ]; then
        case "$tag" in
            _*|-*) under_tag="$tag" ;;
            *)     under_tag="_$tag" ;;
        esac
    fi

    date_str=$(date +%Y%m%d 2>/dev/null || echo "00000000")

    base_name=$($AWK_BIN -v tpl="$tpl" -v tag="$tag" -v utag="$under_tag" -v dt="$date_str" -v kv="$raw_vars" '
    BEGIN {
        n = split(kv, pairs, ";")
        for (i = 1; i <= n; i++) {
            p = index(pairs[i], "=")
            if (p > 0) {
                k = substr(pairs[i], 1, p - 1)
                v = substr(pairs[i], p + 1)
                map["{" k "}"] = v
            }
        }
        map["{TAG}"]  = tag
        map["{_TAG}"] = utag
        map["{DATE}"] = dt

        out = tpl
        for (ph in map) {
            idx = index(out, ph)
            while (idx > 0) {
                out = substr(out, 1, idx - 1) map[ph] substr(out, idx + length(ph))
                idx = index(out, ph)
            }
        }
        gsub(/[ \t\/\\:*?"<>|]+/, "_", out)
        gsub(/_+/, "_", out)
        sub(/^_+|_+$/, "", out)
        sub(/\.zip$/i, "", out)
        if (out == "") out = "overclock_gpu_output"
        print out
    }')

    if [ "$overwrite" = "0" ] && [ -f "$out_dir/${base_name}.zip" ]; then
        ver=2
        while [ -f "$out_dir/${base_name}_v${ver}.zip" ]; do
            ver=$(( ver + 1 ))
        done
        echo "$out_dir/${base_name}_v${ver}.zip"
    else
        echo "$out_dir/${base_name}.zip"
    fi
}

create_zip() {
    src_dir="$1"
    dest_zip="$2"
    tmp_zip="${dest_zip}.tmp"
    rm -f "$tmp_zip"

    case "$ZIP_MODE" in
        zip)
            (cd "$src_dir" && "$ZIP_BIN" -r -0 -q "$tmp_zip" .)
            ;;
        7za)
            (cd "$src_dir" && "$ZIP_BIN" a -tzip -mx=0 "$tmp_zip" . >/dev/null)
            ;;
        python3)
            python3 - "$src_dir" "$tmp_zip" << 'PYEOF'
import os, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(dst, "w", compression=zipfile.ZIP_STORED) as zf:
    for root, dirs, files in os.walk(src):
        dirs.sort()
        files.sort()
        rel_root = os.path.relpath(root, src)
        if rel_root != ".":
            zf.write(root, rel_root)
        for f in files:
            p = os.path.join(root, f)
            zf.write(p, os.path.relpath(p, src))
PYEOF
            ;;
    esac

    # Verifikasi ZIP
    if [ -n "$UNZIP_BIN" ]; then
        $UNZIP_BIN -tq "$tmp_zip" >/dev/null
    elif [ "$ZIP_MODE" = "7za" ]; then
        "$ZIP_BIN" t "$tmp_zip" >/dev/null
    elif command -v python3 >/dev/null 2>&1; then
        python3 -m zipfile -t "$tmp_zip" >/dev/null
    fi

    mv -f "$tmp_zip" "$dest_zip"
}

echo "========================================="
echo " OverclockingTools Sandbox Build [$MODE]"
echo "========================================="

# 1. Load & validate configuration for selected mode
if [ "$MODE" = "1opp" ]; then
    KO_CFG="$CONF_DIR/1opp.conf"
    NAME_CFG="$CONF_DIR/1opp_name.conf"
    DTS_CFG="$CONF_DIR/1opp_dts.conf"
    OUT_DIR="$ROOT_DIR/out/1opp"

    [ -f "$KO_CFG" ]   || { echo "[ERROR] Config file not found: $KO_CFG"; exit 1; }
    [ -f "$NAME_CFG" ] || { echo "[ERROR] Naming config not found: $NAME_CFG"; exit 1; }

    MHZ=$(read_kv "$KO_CFG" "MHZ")
    VOLT_UV=$(read_kv "$KO_CFG" "VOLT_UV")
    VSRAM_UV=$(read_kv "$KO_CFG" "VSRAM_UV")
    SEP_DTS=$(read_kv "$NAME_CFG" "SEPARATE_DTS_CONF")
    [ -n "$SEP_DTS" ] || SEP_DTS="0"

    for n in "$MHZ" "$VOLT_UV" "$VSRAM_UV"; do
        case "$n" in
            ""|*[!0-9]*) echo "[ERROR] Invalid MHZ/VOLT_UV/VSRAM_UV in $KO_CFG."; exit 1 ;;
        esac
        [ "$n" -gt 0 ] || { echo "[ERROR] Values in $KO_CFG must be > 0."; exit 1; }
    done

    if [ "$SEP_DTS" = "1" ]; then
        [ -f "$DTS_CFG" ] || { echo "[ERROR] SEPARATE_DTS_CONF=1 but $DTS_CFG is missing."; exit 1; }
        DTS_MHZ=$(read_kv "$DTS_CFG" "MHZ")
        DTS_VOLT_UV=$(read_kv "$DTS_CFG" "VOLT_UV")
        for n in "$DTS_MHZ" "$DTS_VOLT_UV"; do
            case "$n" in
                ""|*[!0-9]*) echo "[ERROR] Invalid MHZ/VOLT_UV in $DTS_CFG."; exit 1 ;;
            esac
            [ "$n" -gt 0 ] || { echo "[ERROR] Values in $DTS_CFG must be > 0."; exit 1; }
        done
    else
        DTS_CFG="$KO_CFG"
        DTS_MHZ="$MHZ"
        DTS_VOLT_UV="$VOLT_UV"
        cat > "$CONF_DIR/1opp_dts.conf" << EOF
# [EN] AUTO-SYNCED from 1opp.conf (SEPARATE_DTS_CONF=0 in 1opp_name.conf). Edit 1opp.conf only, or set SEPARATE_DTS_CONF=1.
# [ID] AUTO-SYNCED dari 1opp.conf (SEPARATE_DTS_CONF=0 di 1opp_name.conf). Edit 1opp.conf saja, atau set SEPARATE_DTS_CONF=1.
MHZ=$MHZ
VOLT_UV=$VOLT_UV
EOF
    fi

    VOLT_MV=$(uv_to_mv "$VOLT_UV")
    VSRAM_MV=$(uv_to_mv "$VSRAM_UV")
    VARS="MODE=1opp;MHZ=$MHZ;VOLT_UV=$VOLT_UV;VSRAM_UV=$VSRAM_UV;VOLT_MV=$VOLT_MV;VSRAM_MV=$VSRAM_MV"
    OUT_ZIP=$(resolve_zip_path "$OUT_DIR" "$NAME_CFG" "$VARS")

    # Save expected 45-OPP table for compiled DTB verification
    EXP_DTS_CFG="$WORK_VB_DIR/expected_dts.txt"
    : > "$EXP_DTS_CFG"
    i=0
    while [ "$i" -lt 45 ]; do
        printf "opp%02d %d %d\n" "$i" "$DTS_MHZ" "$DTS_VOLT_UV" >> "$EXP_DTS_CFG"
        i=$(( i + 1 ))
    done
else
    KO_CFG="$CONF_DIR/45opp.conf"
    NAME_CFG="$CONF_DIR/45opp_name.conf"
    DTS_CFG="$CONF_DIR/45opp_dts.conf"
    OUT_DIR="$ROOT_DIR/out/45opp"

    [ -f "$KO_CFG" ]   || { echo "[ERROR] Config file not found: $KO_CFG"; exit 1; }
    [ -f "$NAME_CFG" ] || { echo "[ERROR] Naming config not found: $NAME_CFG"; exit 1; }

    SEP_DTS=$(read_kv "$NAME_CFG" "SEPARATE_DTS_CONF")
    [ -n "$SEP_DTS" ] || SEP_DTS="0"

    # Parse 45opp.conf summary for validation & ZIP naming
    SUMMARY=$($AWK_BIN '
    {
        sub(/\r$/, "")
        sub(/#.*/, "")
        if ($0 ~ /^[ \t]*$/) next
        raw = $1
        sub(/^(opp|OPP)/, "", raw)
        if (raw !~ /^[0-9]+$/) { printf "[ERROR] Invalid OPP entry: %s\n", $1 > "/dev/stderr"; exit 2 }
        idx = raw + 0
        if (idx < 0 || idx > 44) { printf "[ERROR] OPP index out of range (0..44): %s\n", $1 > "/dev/stderr"; exit 2 }
        if ($2 !~ /^[0-9]+$/ || $3 !~ /^[0-9]+$/ || $4 !~ /^[0-9]+$/) {
            printf "[ERROR] Invalid numeric value at OPP%02d\n", idx > "/dev/stderr"; exit 2
        }
        mhz = $2 + 0; uv = $3 + 0; vs = $4 + 0
        if (mhz <= 0 || uv <= 0 || vs <= 0) {
            printf "[ERROR] Values must be > 0 at OPP%02d\n", idx > "/dev/stderr"; exit 2
        }
        if (cnt == 0 || mhz > max_mhz) max_mhz = mhz
        if (cnt == 0 || mhz < min_mhz) min_mhz = mhz
        if (idx == 0) { top_mhz = mhz; top_uv = uv; top_vs = vs; has_top = 1 }
        if (idx == 44) { bot_mhz = mhz; bot_uv = uv; has_bot = 1 }
        last_uv = uv
        cnt++
    }
    END {
        if (cnt == 0) { print "[ERROR] 45OPP config is empty!" > "/dev/stderr"; exit 2 }
        if (!has_top) { top_mhz = max_mhz; top_uv = last_uv; top_vs = last_uv }
        if (!has_bot) { bot_mhz = min_mhz; bot_uv = last_uv }
        printf "%d;%d;%d;%d;%d;%d\n", max_mhz, min_mhz, top_uv, top_vs, bot_uv, cnt
    }' "$KO_CFG")

    IFS=';' read -r MAX_MHZ MIN_MHZ TOP_UV TOP_VS BOT_UV ROW_CNT << EOF
$SUMMARY
EOF

    if [ "$ROW_CNT" -lt 45 ]; then
        echo "[WARNING] Only $ROW_CNT entries in $KO_CFG (expected 45 entries: 00-44)."
    fi

    if [ "$SEP_DTS" = "1" ]; then
        [ -f "$DTS_CFG" ] || { echo "[ERROR] SEPARATE_DTS_CONF=1 but $DTS_CFG is missing."; exit 1; }
    else
        DTS_CFG="$KO_CFG"
        {
            echo "# [EN] AUTO-SYNCED from 45opp.conf (SEPARATE_DTS_CONF=0 in 45opp_name.conf). Edit 45opp.conf only, or set SEPARATE_DTS_CONF=1."
            echo "# [ID] AUTO-SYNCED dari 45opp.conf (SEPARATE_DTS_CONF=0 di 45opp_name.conf). Edit 45opp.conf saja, atau set SEPARATE_DTS_CONF=1."
            $AWK_BIN '{
                sub(/\r$/, "")
                sub(/#.*/, "")
                if ($0 ~ /^[ \t]*$/) next
                raw = $1; sub(/^(opp|OPP)/, "", raw)
                printf "opp%02d %d %d\n", raw + 0, $2 + 0, $3 + 0
            }' "$KO_CFG"
        } > "$CONF_DIR/45opp_dts.conf"
    fi

    VOLT_MV=$(uv_to_mv "$TOP_UV")
    VSRAM_MV=$(uv_to_mv "$TOP_VS")
    VARS="MODE=45opp;MAX_MHZ=$MAX_MHZ;MIN_MHZ=$MIN_MHZ;MHZ=$MAX_MHZ;VOLT_UV=$TOP_UV;VSRAM_UV=$TOP_VS;MIN_VOLT_UV=$BOT_UV;VOLT_MV=$VOLT_MV;VSRAM_MV=$VSRAM_MV"
    OUT_ZIP=$(resolve_zip_path "$OUT_DIR" "$NAME_CFG" "$VARS")

    EXP_DTS_CFG="$WORK_VB_DIR/expected_dts.txt"
    $AWK_BIN '{
        sub(/\r$/, "")
        sub(/#.*/, "")
        if ($0 ~ /^[ \t]*$/) next
        raw = $1; sub(/^(opp|OPP)/, "", raw)
        printf "opp%02d %d %d\n", raw + 0, $2 + 0, $3 + 0
    }' "$DTS_CFG" > "$EXP_DTS_CFG"
fi

echo "[1/5] Output target : $OUT_ZIP"

# 2. Patch KO di Making/generate/mtkgpu
PATCHED_KO="$GEN_KO_DIR/mtk_gpufreq_mt6789_patched.ko"
echo "[2/5] Patching kernel module (mtk_gpufreq_mt6789.ko)..."
if [ "$MODE" = "1opp" ]; then
    sh "$STEP_DIR/patch_1opp_ko.sh" "$SRC_KO" "$KO_CFG" "$PATCHED_KO"
else
    sh "$STEP_DIR/patch_45opp_ko.sh" patch "$SRC_KO" "$KO_CFG" "$PATCHED_KO"
fi

# 3. Prepare vendor_boot work directory & patch DTS
echo "[3/5] Patching vendor_boot DTB (opp-table0)..."
cp -f "$SRC_VB_IMG" "$WORK_VB_DIR/vendor_boot.img"

if [ -s "$SRC_DTS" ] && [ -s "$SRC_RAMDISK" ]; then
    cp -f "$SRC_DTS" "$WORK_VB_DIR/dtb.dts"
    cp -f "$SRC_RAMDISK" "$WORK_VB_DIR/ramdisk.cpio"
else
    (cd "$WORK_VB_DIR" && "$MAGISKBOOT_BIN" unpack vendor_boot.img >/dev/null)
    DTB_IN="$WORK_VB_DIR/dtb"
    [ -s "$DTB_IN" ] || DTB_IN="$WORK_VB_DIR/kernel_dtb"
    [ -s "$DTB_IN" ] || { echo "[ERROR] dtb not found after unpacking vendor_boot.img."; exit 1; }
    "$DTC_BIN" -q -I dtb -O dts -o "$WORK_VB_DIR/dtb.dts" "$DTB_IN"
fi

if [ "$MODE" = "1opp" ]; then
    sh "$STEP_DIR/patch_1opp_dts.sh" "$WORK_VB_DIR/dtb.dts" "$DTS_CFG" "$WORK_VB_DIR/dtb_patched.dts"
else
    sh "$STEP_DIR/patch_45opp_dts.sh" patch "$WORK_VB_DIR/dtb.dts" "$DTS_CFG" "$WORK_VB_DIR/dtb_patched.dts"
fi

cp -f "$WORK_VB_DIR/dtb_patched.dts" "$GEN_VB_DIR/dtb_patched.dts"

# Compile DTS -> DTB and verify round-trip
"$DTC_BIN" -q -I dts -O dtb -o "$WORK_VB_DIR/dtb" "$WORK_VB_DIR/dtb_patched.dts"
"$DTC_BIN" -q -I dtb -O dts -o "$WORK_VB_DIR/dtb_verify.dts" "$WORK_VB_DIR/dtb"

ACTUAL_VERIFY="$WORK_VB_DIR/actual_dts.txt"
sh "$STEP_DIR/patch_45opp_dts.sh" dump "$WORK_VB_DIR/dtb_verify.dts" "$ACTUAL_VERIFY" >/dev/null

$AWK_BIN '
NR == FNR {
    sub(/#.*/, "")
    if ($0 ~ /^[ \t]*$/) next
    exp_mhz[$1] = $2 + 0
    exp_uv[$1]  = $3 + 0
    next
}
{
    sub(/#.*/, "")
    if ($0 ~ /^[ \t]*$/) next
    if ($1 in exp_mhz) {
        if (($2 + 0) != exp_mhz[$1] || ($3 + 0) != exp_uv[$1]) {
            printf "[ERROR] DTB verification failed at %s: expected %d/%d, actual %d/%d\n", $1, exp_mhz[$1], exp_uv[$1], $2+0, $3+0 > "/dev/stderr"
            err++
        }
        seen[$1] = 1
    }
}
END {
    for (k in exp_mhz) {
        if (!(k in seen)) {
            printf "[ERROR] OPP %s missing in compiled DTB!\n", k > "/dev/stderr"
            err++
        }
    }
    if (err > 0) exit 2
}' "$EXP_DTS_CFG" "$ACTUAL_VERIFY"
echo "[OK] DTB compiled & verified against config."

# 4. Repack vendor_boot.img
echo "[4/5] Repacking vendor_boot.img..."
(cd "$WORK_VB_DIR" && "$MAGISKBOOT_BIN" repack vendor_boot.img >/dev/null 2>&1)
[ -s "$WORK_VB_DIR/new-boot.img" ] || { echo "[ERROR] magiskboot repack failed to produce new-boot.img"; exit 1; }
echo "[OK] vendor_boot.img repacked."

# 5. Pack AnyKernel3 ZIP
echo "[5/5] Creating flashable AnyKernel3 ZIP..."
cp -rf "$SRC_AK_DIR/META-INF" "$STAGING_DIR/"
cp -rf "$SRC_AK_DIR/tools" "$STAGING_DIR/"
cp -f "$SRC_AK_DIR/anykernel.sh" "$STAGING_DIR/anykernel.sh"
mkdir -p "$STAGING_DIR/_vendor_dlkm_modules"
cp -f "$PATCHED_KO" "$STAGING_DIR/_vendor_dlkm_modules/mtk_gpufreq_mt6789.ko"
cp -f "$WORK_VB_DIR/new-boot.img" "$STAGING_DIR/vendor_boot.img"

create_zip "$STAGING_DIR" "$OUT_ZIP"

ZIP_SIZE=$(wc -c < "$OUT_ZIP" | tr -d ' ')
echo "========================================="
echo "[DONE] Mode   : $MODE"
echo "[DONE] Output : $OUT_ZIP"
echo "[DONE] Size   : $ZIP_SIZE bytes"
echo "========================================="
