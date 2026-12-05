#!/system/bin/sh
# DTS & KO hex value calculator (compatible with sh/dash/mksh/bash)
# Usage:
#   sh calc_oc.sh                 -> read values from 1opp.conf
#   sh calc_oc.sh 1600 1012500    -> calculate MHZ and UV manually

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
CFG_FILE="$SCRIPT_DIR/1opp.conf"

if [ -n "$1" ]; then
    MHZ="$1"
    UV="${2:-1012500}"
    VSRAM="${3:-$UV}"
elif [ -f "$CFG_FILE" ]; then
    cr=$(printf '\r')
    while IFS='=' read -r k v || [ -n "$k" ]; do
        k=$(printf "%s" "${k%%#*}" | tr -d ' \t')
        v=$(printf "%s" "${v%%#*}" | tr -d ' \t')
        v=${v%$cr}
        case "$k" in
            MHZ) MHZ="$v" ;;
            VOLT_UV) UV="$v" ;;
            VSRAM_UV) VSRAM="$v" ;;
        esac
    done < "$CFG_FILE"
else
    MHZ=1600
    UV=1012500
    VSRAM=1025000
fi

VSRAM="${VSRAM:-$UV}"

awk -v mhz="$MHZ" -v uv="$UV" -v vsram="$VSRAM" '
function u32_le(v) {
    return sprintf("%02X %02X %02X %02X",
        v % 256,
        int(v / 256) % 256,
        int(v / 65536) % 256,
        int(v / 16777216) % 256)
}
BEGIN {
    hz = mhz * 1000000
    hi = int(hz / 4294967296)
    lo = hz - hi * 4294967296
    printf "MHZ               : %d\n", mhz
    printf "VOLT_UV           : %d\n", uv
    printf "VSRAM_UV          : %d\n", vsram
    printf "DTS opp-hz        : <0x%x 0x%x>\n", hi, lo
    printf "DTS opp-microvolt : <0x%x>\n", uv
    printf "KO Hex Freq       : %s\n", u32_le(mhz * 1000)
    printf "KO Hex Volt       : %s\n", u32_le(int(uv / 10))
    printf "KO Hex Vsram      : %s\n", u32_le(int(vsram / 10))
}'
