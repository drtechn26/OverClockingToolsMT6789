#!/system/bin/sh
# One-command / 1-tap shortcut to build 1OPP ZIP
ROOT_DIR=$(cd "$(dirname "$0")" && pwd)
exec sh "$ROOT_DIR/Making/generate/build.sh" 1opp
