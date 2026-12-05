#!/system/bin/sh
# Dump, patch, and verify OPP00-OPP44 in mtk_gpufreq_mt6789.ko
# Start offset OPP00: 0x0BC10 (48144 dec), Stride: 24 bytes (0x18)
# Usage:
#   sh patch_45opp_ko.sh dump   [input_ko] [out_cfg]
#   sh patch_45opp_ko.sh patch  [input_ko] [cfg_file] [output_ko]
#   sh patch_45opp_ko.sh verify [target_ko]

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
. "$SCRIPT_DIR/env.sh"

START_OFFSET=48144
STRIDE=24
TOTAL_OPP=45

CMD="${1:-}"
KO_FILE="${2:-$ROOT_DIR/source/mtkgpu/mtk_gpufreq_mt6789.ko}"

dump_config() {
    CFG_OUT="${3:-$ROOT_DIR/Making/conf/45opp.conf}"
    [ -f "$KO_FILE" ] || { echo "[ERROR] KO file not found: $KO_FILE"; exit 1; }
    mkdir -p "$(dirname "$CFG_OUT")"

    {
        echo "# [EN] Format: OPP MHZ VOLT_UV VSRAM_UV (used for both mtk_gpufreq_mt6789.ko & DTB opp-table0)"
        echo "# [ID] Format: OPP MHZ VOLT_UV VSRAM_UV (dipakai otomatis untuk mtk_gpufreq_mt6789.ko & DTB opp-table0)"
        echo "# Formula / Rumus: KO_Freq = MHZ * 1000 | KO_Volt/Vsram = UV / 10"
        echo "# Example / Contoh: 00 1600 1012500 1012500"
    } > "$CFG_OUT"

    i=0
    while [ "$i" -lt "$TOTAL_OPP" ]; do
        off=$(( START_OFFSET + i * STRIDE ))
        set -- $($OD_BIN -A n -t u4 -j "$off" -N 12 "$KO_FILE")
        [ "$#" -eq 3 ] || { echo "[ERROR] Failed to read offset $off"; exit 1; }
        mhz=$(( $1 / 1000 ))
        volt_uv=$(( $2 * 10 ))
        vsram_uv=$(( $3 * 10 ))
        printf "%02d %d %d %d\n" "$i" "$mhz" "$volt_uv" "$vsram_uv" >> "$CFG_OUT"
        i=$(( i + 1 ))
    done

    echo "[OK] KO config dumped: $CFG_OUT ($TOTAL_OPP OPPs)"
}

patch_from_config() {
    CFG_IN="${3:-$ROOT_DIR/Making/conf/45opp.conf}"
    if [ -n "${4:-}" ]; then
        OUT_FILE="$4"
    else
        base=$(basename "$KO_FILE" .ko)
        OUT_FILE="$ROOT_DIR/Making/generate/mtkgpu/${base}_patched.ko"
    fi

    [ -f "$KO_FILE" ] || { echo "[ERROR] KO file not found: $KO_FILE"; exit 1; }
    [ -f "$CFG_IN" ]  || { echo "[ERROR] Config file not found: $CFG_IN"; exit 1; }

    mkdir -p "$(dirname "$OUT_FILE")"
    cp -f "$KO_FILE" "$OUT_FILE"

    cr=$(printf '\r')
    count=0

    while read -r opp mhz volt_uv vsram_uv extra || [ -n "$opp" ]; do
        opp=${opp%$cr}
        case "$opp" in
            ""|\#*) continue ;;
        esac
        vsram_uv=${vsram_uv%$cr}
        vsram_uv=${vsram_uv%%#*}

        idx=$(parse_opp_index "$opp") || {
            echo "[ERROR] Invalid OPP entry in $CFG_IN: '$opp'"
            exit 1
        }

        for n in "$mhz" "$volt_uv" "$vsram_uv"; do
            case "$n" in
                ""|*[!0-9]*)
                    echo "[ERROR] Non-numeric value at OPP$idx in $CFG_IN: mhz='$mhz' volt='$volt_uv' vsram='$vsram_uv'"
                    exit 1
                    ;;
            esac
            if [ "$n" -le 0 ]; then
                echo "[ERROR] Values must be > 0 at OPP$idx in $CFG_IN"
                exit 1
            fi
        done

        if [ "$vsram_uv" -lt "$volt_uv" ]; then
            echo "[WARNING] OPP$(printf '%02d' "$idx"): VSRAM_UV ($vsram_uv) < VOLT_UV ($volt_uv)"
        fi

        off=$(( START_OFFSET + idx * STRIDE ))
        freq_val=$(( mhz * 1000 ))
        volt_val=$(( volt_uv / 10 ))
        vsram_val=$(( vsram_uv / 10 ))

        bytes="$(pack_u32_le_octal "$freq_val")$(pack_u32_le_octal "$volt_val")$(pack_u32_le_octal "$vsram_val")"
        printf '%b' "$bytes" | $DD_BIN of="$OUT_FILE" bs=1 seek="$off" count=12 conv=notrunc 2>/dev/null

        set -- $($OD_BIN -A n -t u4 -j "$off" -N 12 "$OUT_FILE")
        if [ "$#" -ne 3 ] || [ "$1" -ne "$freq_val" ] || [ "$2" -ne "$volt_val" ] || [ "$3" -ne "$vsram_val" ]; then
            echo "[ERROR] KO verification failed at OPP$idx (offset $off)"
            exit 1
        fi
        count=$(( count + 1 ))
    done < "$CFG_IN"

    [ "$count" -gt 0 ] || { echo "[ERROR] No valid OPP entries found in $CFG_IN"; exit 1; }
    echo "[OK] $count KO OPPs patched & verified: $OUT_FILE"
}

verify_ko() {
    [ -f "$KO_FILE" ] || { echo "[ERROR] KO file not found: $KO_FILE"; exit 1; }
    printf "%-4s %-8s %-8s %-10s %-10s\n" "OPP" "OFFSET" "MHZ" "VOLT_UV" "VSRAM_UV"
    i=0
    while [ "$i" -lt "$TOTAL_OPP" ]; do
        off=$(( START_OFFSET + i * STRIDE ))
        set -- $($OD_BIN -A n -t u4 -j "$off" -N 12 "$KO_FILE")
        printf "%02d   0x%05X  %-8d %-10d %-10d\n" "$i" "$off" "$(( $1 / 1000 ))" "$(( $2 * 10 ))" "$(( $3 * 10 ))"
        i=$(( i + 1 ))
    done
}

case "$CMD" in
    dump)   dump_config "$@" ;;
    patch)  patch_from_config "$@" ;;
    verify) verify_ko ;;
    *)
        echo "Usage:"
        echo "  sh patch_45opp_ko.sh dump   [input_ko] [out_cfg]"
        echo "  sh patch_45opp_ko.sh patch  [input_ko] [cfg_file] [output_ko]"
        echo "  sh patch_45opp_ko.sh verify [target_ko]"
        exit 1
        ;;
esac
