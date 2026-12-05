#!/system/bin/sh
# Initialize executable tools in /data/drtechn/tools (needed for non-Termux root runners such as MT Manager)
# Usage:
#   sudo sh setuptools.sh            -> Copy tools/ if missing (or re-apply chmod 777 if present)
#   sudo sh setuptools.sh --refresh  -> Replace /data/drtechn/tools to match current tools/

ROOT_DIR=$(cd "$(dirname "$0")" && pwd)
SRC="$ROOT_DIR/tools"
DEST="/data/drtechn/tools"
REFRESH=0

case "${1:-}" in
    --refresh|-f|refresh) REFRESH=1 ;;
esac

if [ ! -d "$SRC" ]; then
    echo "[ERROR] Source directory not found: $SRC"
    exit 1
fi

if [ "$(id -u 2>/dev/null || echo 1000)" -ne 0 ]; then
    echo "[INFO] Running without root access (uid != 0)."
    echo "[INFO] In Termux, binaries in \$PREFIX/bin are already used directly without setuptools.sh."
    echo "[INFO] To copy tools to $DEST (for MT Manager / non-Termux root), run: sudo sh $0"
    exit 0
fi

if [ "$REFRESH" -eq 0 ] && [ -d "$DEST" ] && [ -n "$(ls -A "$DEST" 2>/dev/null)" ]; then
    echo "[SKIP] $DEST already contains files. Use '--refresh' to re-sync."
    chmod 755 /data/drtechn
    chmod -R 777 "$DEST"
    echo "[OK] Re-applied chmod 777 across $DEST."
    exit 0
fi

echo "[INFO] Copying core binaries to $DEST..."
rm -rf "$DEST"
mkdir -p "$DEST"
cp -rf "$SRC/." "$DEST/"
chmod 755 /data/drtechn
chmod -R 777 "$DEST"

echo "[OK] Copy completed and chmod 777 active in $DEST."
