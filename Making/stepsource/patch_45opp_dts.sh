#!/system/bin/sh
# Dump, patch, and verify OPP00-OPP44 under opp-table0 in dtb.dts
# Supports both 3-column (opp00 MHZ VOLT_UV) and 4-column (00 MHZ VOLT_UV VSRAM_UV) configs
# Usage:
#   sh patch_45opp_dts.sh dump   [input_dts] [out_cfg]
#   sh patch_45opp_dts.sh patch  [input_dts] [cfg_file] [output_dts]
#   sh patch_45opp_dts.sh verify [target_dts]

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
. "$SCRIPT_DIR/env.sh"

TABLE_NAME="opp-table0"
CMD="${1:-}"
DTS_FILE="${2:-$ROOT_DIR/source/vendor_boot/dtb.dts}"

read_dts_opp_table() {
    mode="$1"
    $AWK_BIN -v tbl="$TABLE_NAME" -v mode="$mode" '
    BEGIN {
        for (i = 32; i <= 126; i++) ord[sprintf("%c", i)] = i
    }
    function hex2dec(s,    i, c, v, n) {
        gsub(/^[ \t]*0[xX]/, "", s)
        s = tolower(s)
        v = 0
        n = length(s)
        for (i = 1; i <= n; i++) {
            c = substr(s, i, 1)
            v = v * 16 + (index("0123456789abcdef", c) - 1)
        }
        return v
    }
    function decode_dts_str(line,    i, ch, n, hex, oct, b_idx, bytes, val, in_q, esc, j) {
        sub(/^[^=]*=[ \t]*/, "", line)
        sub(/;[ \t]*$/, "", line)
        b_idx = 0; in_q = 0; n = length(line)
        for (i = 1; i <= n; i++) {
            ch = substr(line, i, 1)
            if (!in_q) { if (ch == "\"") in_q = 1; continue }
            if (ch == "\"") { in_q = 0; bytes[++b_idx] = 0; continue }
            if (ch == "\\") {
                i++; esc = substr(line, i, 1)
                if (esc == "a") bytes[++b_idx] = 7
                else if (esc == "b") bytes[++b_idx] = 8
                else if (esc == "t") bytes[++b_idx] = 9
                else if (esc == "n") bytes[++b_idx] = 10
                else if (esc == "v") bytes[++b_idx] = 11
                else if (esc == "f") bytes[++b_idx] = 12
                else if (esc == "r") bytes[++b_idx] = 13
                else if (esc == "\\" || esc == "\"") bytes[++b_idx] = (esc == "\\") ? 92 : 34
                else if (esc == "x") {
                    hex = tolower(substr(line, i+1, 2)); i += 2
                    bytes[++b_idx] = hex2dec(hex)
                } else if (esc ~ /[0-7]/) {
                    oct = esc
                    if (substr(line, i+1, 1) ~ /[0-7]/) oct = oct substr(line, ++i, 1)
                    if (substr(line, i+1, 1) ~ /[0-7]/) oct = oct substr(line, ++i, 1)
                    val = 0
                    for (j = 1; j <= length(oct); j++) val = val * 8 + substr(oct, j, 1)
                    bytes[++b_idx] = val
                }
            } else {
                bytes[++b_idx] = ord[ch]
            }
        }
        if (b_idx >= 4) return bytes[1]*16777216 + bytes[2]*65536 + bytes[3]*256 + bytes[4]
        return 0
    }
    {
        sub(/\r$/, "")
        if (!in_table) {
            if ($0 ~ "(^|[ \t])" tbl "[ \t]*[{]") {
                in_table = 1; t1 = $0; t2 = $0
                depth = gsub(/[{]/, "", t1) - gsub(/[}]/, "", t2)
                cur_opp = ""
            }
            next
        }
        if (depth == 1 && $0 ~ /^[ \t]*opp[0-9]+[ \t]*[{]/) {
            cur_opp = $0; sub(/^[ \t]*/, "", cur_opp); sub(/[ \t]*[{].*$/, "", cur_opp)
            if (!(cur_opp in seen)) { seen[cur_opp] = 1; order[++cnt] = cur_opp }
        } else if (depth == 2 && cur_opp != "") {
            if ($0 ~ /^[ \t]*opp-hz[ \t]*=/) {
                line = $0; sub(/^.*</, "", line); sub(/>.*$/, "", line); gsub(/^[ \t]+|[ \t]+$/, "", line)
                raw_hz[cur_opp] = line
                n = split(line, p, /[ \t]+/)
                hz = (n >= 2) ? hex2dec(p[1]) * 4294967296 + hex2dec(p[2]) : hex2dec(p[1])
                mhz[cur_opp] = int(hz / 1000000 + 0.5)
            } else if ($0 ~ /^[ \t]*opp-microvolt[ \t]*=/) {
                if ($0 ~ /</) {
                    line = $0; sub(/^.*</, "", line); sub(/>.*$/, "", line); gsub(/^[ \t]+|[ \t]+$/, "", line)
                    raw_uv[cur_opp] = line
                    split(line, p, /[ \t]+/)
                    uv[cur_opp] = hex2dec(p[1])
                } else {
                    uv[cur_opp] = decode_dts_str($0)
                    raw_uv[cur_opp] = sprintf("0x%x", uv[cur_opp])
                }
            }
        }
        t1 = $0; t2 = $0
        depth += gsub(/[{]/, "", t1) - gsub(/[}]/, "", t2)
        if (depth < 2) cur_opp = ""
        if (depth <= 0) in_table = 0
    }
    END {
        for (i = 1; i <= cnt; i++) {
            k = order[i]
            if (mode == "dump") {
                printf "%s %d %d\n", k, mhz[k], uv[k]
            } else {
                printf "%-6s %-8d %-18s %-10d %-12s\n", k, mhz[k], raw_hz[k], uv[k], raw_uv[k]
            }
        }
    }' "$DTS_FILE"
}

dump_config() {
    CFG_OUT="${3:-$ROOT_DIR/Making/conf/45opp_dts.conf}"
    [ -f "$DTS_FILE" ] || { echo "[ERROR] DTS file not found: $DTS_FILE"; exit 1; }
    mkdir -p "$(dirname "$CFG_OUT")"

    {
        echo "# [EN] Format: OPP MHZ VOLT_UV (used when SEPARATE_DTS_CONF=1 in 45opp_name.conf)"
        echo "# [ID] Format: OPP MHZ VOLT_UV (dipakai jika SEPARATE_DTS_CONF=1 di 45opp_name.conf)"
        echo "# Formula / Rumus: opp-hz = MHZ * 1000000 (hex) | opp-microvolt = VOLT_UV (hex)"
        echo "# Example / Contoh: opp00 1600 1012500"
    } > "$CFG_OUT"

    read_dts_opp_table "dump" >> "$CFG_OUT"

    total=$(grep -c '^opp[0-9]' "$CFG_OUT" || true)
    echo "[OK] DTS config dumped: $CFG_OUT ($total OPPs from $TABLE_NAME)"
}

patch_from_config() {
    CFG_IN="${3:-$ROOT_DIR/Making/conf/45opp_dts.conf}"
    if [ -n "${4:-}" ]; then
        OUT_FILE="$4"
    else
        base=$(basename "$DTS_FILE" .dts)
        OUT_FILE="$ROOT_DIR/Making/generate/vendor_boot/${base}_patched.dts"
    fi

    [ -f "$DTS_FILE" ] || { echo "[ERROR] DTS file not found: $DTS_FILE"; exit 1; }
    [ -f "$CFG_IN" ]   || { echo "[ERROR] Config file not found: $CFG_IN"; exit 1; }

    mkdir -p "$(dirname "$OUT_FILE")"

    $AWK_BIN -v tbl="$TABLE_NAME" '
    NR == FNR {
        sub(/\r$/, "")
        sub(/#.*/, "")
        if ($0 ~ /^[ \t]*$/) next
        raw = $1
        sub(/^(opp|OPP)/, "", raw)
        if (raw !~ /^[0-9]+$/) {
            printf "[ERROR] Invalid OPP key: %s\n", $1 > "/dev/stderr"
            exit 2
        }
        idx = raw + 0
        if (idx < 0 || idx > 44) {
            printf "[ERROR] OPP index out of range (0..44): %s\n", $1 > "/dev/stderr"
            exit 2
        }
        if ($2 !~ /^[0-9]+$/ || $3 !~ /^[0-9]+$/ || ($2 + 0) <= 0 || ($3 + 0) <= 0) {
            printf "[ERROR] Invalid MHZ/VOLT_UV at %s\n", $1 > "/dev/stderr"
            exit 2
        }
        key = sprintf("opp%02d", idx)
        cfg_mhz[key] = $2 + 0
        cfg_uv[key]  = $3 + 0
        cfg_cnt++
        next
    }
    {
        sub(/\r$/, "")
        if (!in_table) {
            if ($0 ~ "(^|[ \t])" tbl "[ \t]*[{]") {
                in_table = 1; t1 = $0; t2 = $0
                depth = gsub(/[{]/, "", t1) - gsub(/[}]/, "", t2)
                cur_opp = ""
            }
            print $0
            next
        }
        if (depth == 1 && $0 ~ /^[ \t]*opp[0-9]+[ \t]*[{]/) {
            cur_opp = $0; sub(/^[ \t]*/, "", cur_opp); sub(/[ \t]*[{].*$/, "", cur_opp)
            idx = substr(cur_opp, 4) + 0
            cur_opp = sprintf("opp%02d", idx)
        } else if (depth == 2 && cur_opp != "" && (cur_opp in cfg_mhz)) {
            if ($0 ~ /^[ \t]*opp-hz[ \t]*=/) {
                match($0, /^[ \t]*/)
                indent = substr($0, 1, RLENGTH)
                hz = cfg_mhz[cur_opp] * 1000000
                hi = int(hz / 4294967296)
                lo = hz - hi * 4294967296
                $0 = sprintf("%sopp-hz = <0x%x 0x%x>;", indent, hi, lo)
                patched++
            } else if ($0 ~ /^[ \t]*opp-microvolt[ \t]*=/) {
                match($0, /^[ \t]*/)
                indent = substr($0, 1, RLENGTH)
                $0 = sprintf("%sopp-microvolt = <0x%x>;", indent, cfg_uv[cur_opp])
            }
        }
        print $0
        t1 = $0; t2 = $0
        depth += gsub(/[{]/, "", t1) - gsub(/[}]/, "", t2)
        if (depth < 2) cur_opp = ""
        if (depth <= 0) in_table = 0
    }
    END {
        if (cfg_cnt == 0 || patched == 0) {
            printf "[ERROR] No DTS OPP entries were patched!\n" > "/dev/stderr"
            exit 2
        }
    }' "$CFG_IN" "$DTS_FILE" > "$OUT_FILE"

    echo "[OK] DTS patch completed: $OUT_FILE"
}

verify_dts() {
    [ -f "$DTS_FILE" ] || { echo "[ERROR] DTS file not found: $DTS_FILE"; exit 1; }
    printf "%-6s %-8s %-18s %-10s %-12s\n" "OPP" "MHZ" "OPP-HZ (HEX)" "VOLT_UV" "OPP-UV (HEX)"
    read_dts_opp_table "verify"
}

case "$CMD" in
    dump)   dump_config "$@" ;;
    patch)  patch_from_config "$@" ;;
    verify) verify_dts ;;
    *)
        echo "Usage:"
        echo "  sh patch_45opp_dts.sh dump   [input_dts] [out_cfg]"
        echo "  sh patch_45opp_dts.sh patch  [input_dts] [cfg_file] [output_dts]"
        echo "  sh patch_45opp_dts.sh verify [target_dts]"
        exit 1
        ;;
esac
