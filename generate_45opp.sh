#!/system/bin/sh
# One-command / 1-tap shortcut to build 45OPP ZIP
ROOT_DIR=$(cd "$(dirname "$0")" && pwd)
exec sh "$ROOT_DIR/Making/generate/build.sh" 45opp
