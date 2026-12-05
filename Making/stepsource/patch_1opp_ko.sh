#!/system/bin/sh
# Uniformly patch OPP00-OPP44 using a single config file (1opp.conf)
# Target: mtk_gpufreq_mt6789.ko | Start: 0x0BC10 (48144) | Stride: 24 bytes
# Usage:
#   sh patch_1opp_ko.sh [input_ko] [config_file] [output_ko]

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
. "$SCRIPT_DIR/env.sh"

KO_FILE="${1:-$ROOT_DIR/source/mtkgpu/mtk_gpufreq_mt6789.ko}"
CFG_FILE="${2:-$ROOT_DIR/Making/conf/1opp.conf}"
OUT_FILE="${3:-$ROOT_DIR/Making/generate/mtkgpu/mtk_gpufreq_mt6789_1opp_patched.ko}"

START_OFFSET=48144
STRIDE=24
TOTAL_OPP=45

[ -f "$CFG_FILE" ] || { echo "[ERROR] Config file not found: $CFG_FILE"; exit 1; }
[ -f "$KO_FILE" ]  || { echo "[ERROR] KO file not found: $KO_FILE"; exit 1; }

mkdir -p "$(dirname "$OUT_FILE")"

cr=$(printf '\r')
MHZ=""
VOLT_UV=""
VSRAM_UV=""

while IFS='=' read -r key val || [ -n "$key" ]; do
    key=$(printf "%s" "${key%%#*}" | tr -d ' \t')
    val=$(printf "%s" "${val%%#*}" | tr -d ' \t')
    val=${val%$cr}
    case "$key" in
        MHZ)      MHZ="$val" ;;
        VOLT_UV)  VOLT_UV="$val" ;;
        VSRAM_UV) VSRAM_UV="$val" ;;
    esac
done < "$CFG_FILE"

for n in "$MHZ" "$VOLT_UV" "$VSRAM_UV"; do
    case "$n" in
        ""|*[!0-9]*)
            echo "[ERROR] MHZ, VOLT_UV, and VSRAM_UV in $CFG_FILE must be integers."
            exit 1
            ;;
    esac
    if [ "$n" -le 0 ]; then
        echo "[ERROR] MHZ, VOLT_UV, and VSRAM_UV must be > 0."
        exit 1
    fi
done

if [ "$VSRAM_UV" -lt "$VOLT_UV" ]; then
    echo "[WARNING] VSRAM_UV ($VSRAM_UV) is lower than VOLT_UV ($VOLT_UV)."
fi

FREQ_VAL=$(( MHZ * 1000 ))
VOLT_VAL=$(( VOLT_UV / 10 ))
VSRAM_VAL=$(( VSRAM_UV / 10 ))

echo "=== KO 1OPP CONFIG ==="
echo "MHZ             : $MHZ MHz"
echo "VOLT_UV         : $VOLT_UV uV"
echo "VSRAM_UV        : $VSRAM_UV uV"
echo "KO Hex Freq     : $(format_u32_le_hex "$FREQ_VAL")"
echo "KO Hex Volt     : $(format_u32_le_hex "$VOLT_VAL")"
echo "KO Hex Vsram    : $(format_u32_le_hex "$VSRAM_VAL")"
echo "======================"

PAYLOAD="$(pack_u32_le_octal "$FREQ_VAL")$(pack_u32_le_octal "$VOLT_VAL")$(pack_u32_le_octal "$VSRAM_VAL")"

cp -f "$KO_FILE" "$OUT_FILE"

i=0
while [ "$i" -lt "$TOTAL_OPP" ]; do
    off=$(( START_OFFSET + i * STRIDE ))
    printf '%b' "$PAYLOAD" | $DD_BIN of="$OUT_FILE" bs=1 seek="$off" count=12 conv=notrunc 2>/dev/null
    i=$(( i + 1 ))
done

# Verify all 45 entries
i=0
while [ "$i" -lt "$TOTAL_OPP" ]; do
    off=$(( START_OFFSET + i * STRIDE ))
    set -- $($OD_BIN -A n -t u4 -j "$off" -N 12 "$OUT_FILE")
    if [ "$#" -ne 3 ] || [ "$1" -ne "$FREQ_VAL" ] || [ "$2" -ne "$VOLT_VAL" ] || [ "$3" -ne "$VSRAM_VAL" ]; then
        echo "[ERROR] Verification failed at OPP$i (offset $off): got $1 $2 $3"
        exit 1
    fi
    i=$(( i + 1 ))
done

echo "[OK] $TOTAL_OPP entries (OPP00-OPP44) patched & verified: $OUT_FILE"
