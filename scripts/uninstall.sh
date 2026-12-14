#!/bin/bash
# Quits the app (which stops the boost and restores the volume), then removes it and its two small files.
set -euo pipefail

if pgrep -x Boost >/dev/null; then
    pkill -TERM -x Boost || true
    sleep 2
fi
rm -rf "/Applications/Boost.app"
rm -rf "$HOME/Library/Application Support/BrightnessBoost" "$HOME/Library/Application Support/SoundBoost"
defaults delete local.boost 2>/dev/null || true
echo "Removed. If launch at login was on, macOS drops the entry by itself."
echo "System Settings, Privacy & Security, Screen & System Audio Recording may still list Boost; remove it there if you like."
