#!/bin/bash
# Builds "build/Boost.app" from source. No Xcode project needed.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Boost.app"
SCRATCH="build/spm"

swift build -c release --scratch-path "$SCRATCH"
BINARY="$(swift build -c release --scratch-path "$SCRATCH" --show-bin-path)/Boost"

# The icon only changes when its script does.
if [ ! -f build/AppIcon.icns ] || [ scripts/make-icon.swift -nt build/AppIcon.icns ]; then
    rm -rf build/AppIcon.iconset
    swift scripts/make-icon.swift build/AppIcon.iconset
    iconutil --convert icns --output build/AppIcon.icns build/AppIcon.iconset
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/Boost"
cp src/Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature: enough to run on this Mac, no developer account involved.
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

echo "Built $APP"
