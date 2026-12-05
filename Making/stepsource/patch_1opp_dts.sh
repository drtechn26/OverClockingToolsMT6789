#!/system/bin/sh
# Uniformly patch OPP00-OPP44 under opp-table0 in dtb.dts using 1 config file
# Usage:
#   sh patch_1opp_dts.sh [input_dts] [config_file] [output_dts]

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
. "$SCRIPT_DIR/env.sh"

DTS_FILE="${1:-$ROOT_DIR/source/vendor_boot/dtb.dts}"
CFG_FILE="${2:-$ROOT_DIR/Making/conf/1opp.conf}"
OUT_FILE="${3:-$ROOT_DIR/Making/generate/vendor_boot/dtb_1opp_patched.dts}"
TABLE_NAME="opp-table0"
MAX_OPP=44

[ -f "$CFG_FILE" ] || { echo "[ERROR] Config file not found: $CFG_FILE"; exit 1; }
[ -f "$DTS_FILE" ] || { echo "[ERROR] DTS file not found: $DTS_FILE"; exit 1; }

mkdir -p "$(dirname "$OUT_FILE")"

cr=$(printf '\r')
MHZ=""
VOLT_UV=""

while IFS='=' read -r key val || [ -n "$key" ]; do
    key=$(printf "%s" "${key%%#*}" | tr -d ' \t')
    val=$(printf "%s" "${val%%#*}" | tr -d ' \t')
    val=${val%$cr}
    case "$key" in
        MHZ)     MHZ="$val" ;;
        VOLT_UV) VOLT_UV="$val" ;;
    esac
done < "$CFG_FILE"

for n in "$MHZ" "$VOLT_UV"; do
    case "$n" in
        ""|*[!0-9]*)
            echo "[ERROR] MHZ and VOLT_UV in $CFG_FILE must be integers."
            exit 1
            ;;
    esac
    if [ "$n" -le 0 ]; then
        echo "[ERROR] MHZ and VOLT_UV must be > 0."
        exit 1
    fi
done

HEX_PREVIEW=$($AWK_BIN -v mhz="$MHZ" -v uv="$VOLT_UV" 'BEGIN {
    hz = mhz * 1000000
    hi = int(hz / 4294967296)
    lo = hz - hi * 4294967296
    printf "0x%x 0x%x|0x%x", hi, lo, uv
}')
HZ_HEX="${HEX_PREVIEW%|*}"
UV_HEX="${HEX_PREVIEW#*|}"

echo "=== DTS 1OPP CONFIG ==="
echo "Target Node       : $TABLE_NAME (opp00 - opp$MAX_OPP)"
echo "MHZ               : $MHZ MHz"
echo "VOLT_UV           : $VOLT_UV uV"
echo "DTS opp-hz        : <$HZ_HEX>"
echo "DTS opp-microvolt : <$UV_HEX>"
echo "======================="

$AWK_BIN -v tbl="$TABLE_NAME" -v max_opp="$MAX_OPP" -v hz_hex="$HZ_HEX" -v uv_hex="$UV_HEX" '
{
    sub(/\r$/, "")
    if (!in_table) {
        if ($0 ~ "(^|[ \t])" tbl "[ \t]*[{]") {
            in_table = 1
            t1 = $0; t2 = $0
            depth = gsub(/[{]/, "", t1) - gsub(/[}]/, "", t2)
            active = 0
        }
        print $0
        next
    }
    if (depth == 1 && $0 ~ /^[ \t]*opp[0-9]+[ \t]*[{]/) {
        c = $0; sub(/^[ \t]*/, "", c); sub(/[ \t]*[{].*$/, "", c)
        idx = substr(c, 4) + 0
        active = (idx >= 0 && idx <= max_opp) ? 1 : 0
    } else if (depth == 2 && active) {
        if ($0 ~ /^[ \t]*opp-hz[ \t]*=/) {
            match($0, /^[ \t]*/)
            $0 = sprintf("%sopp-hz = <%s>;", substr($0, 1, RLENGTH), hz_hex)
            patched_hz++
        } else if ($0 ~ /^[ \t]*opp-microvolt[ \t]*=/) {
            match($0, /^[ \t]*/)
            $0 = sprintf("%sopp-microvolt = <%s>;", substr($0, 1, RLENGTH), uv_hex)
            patched_uv++
        }
    }
    print $0
    t1 = $0; t2 = $0
    depth += gsub(/[{]/, "", t1) - gsub(/[}]/, "", t2)
    if (depth < 2) active = 0
    if (depth <= 0) in_table = 0
}
END {
    if (patched_hz == 0 || patched_uv == 0) {
        printf "[ERROR] Node %s not found or not patched!\n", tbl > "/dev/stderr"
        exit 2
    }
}' "$DTS_FILE" > "$OUT_FILE"

echo "[OK] Uniform DTS patch completed: $OUT_FILE"
