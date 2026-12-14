#!/bin/bash
# Builds the app, installs it in /Applications and starts it.
# A running copy is asked to quit first, which stops the boost and restores the volume.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Boost.app"
TARGET="/Applications/Boost.app"

scripts/build.sh

if pgrep -x Boost >/dev/null; then
    pkill -TERM -x Boost || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -x Boost >/dev/null || break
        sleep 0.5
    done
fi

rm -rf "$TARGET"
ditto "$APP" "$TARGET"
open "$TARGET"
echo "Installed and started $TARGET"
