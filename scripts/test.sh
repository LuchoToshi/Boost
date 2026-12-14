#!/bin/bash
# Unit tests against a simulated Mac. Safe to run any time; touches no audio hardware.
# On the real Mac run: "build/Boost.app/Contents/MacOS/Boost" --display --selftest  (or --sound --selftest)
set -euo pipefail
cd "$(dirname "$0")/.."

# Swift Testing needs the macro plugin that ships with Xcode, not the Command Line Tools.
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
swift test --scratch-path build/spm-xcode "$@"
