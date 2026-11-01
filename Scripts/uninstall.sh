#!/bin/bash
# Removes Snappy and everything macOS remembers about it, to test the first-run flow from scratch.
# Usage: Scripts/uninstall.sh            (keeps build/ so you can reinstall without recompiling)
#        Scripts/uninstall.sh --all      (also deletes build/ and .build/)
set -uo pipefail
cd "$(dirname "$0")/.."
BUNDLE_ID=com.snappy.Snappy

if pgrep -x Snappy >/dev/null; then
    pkill -x Snappy
    sleep 1
    echo "Quit Snappy"
fi

# Launch at Login has no per-app command-line reset; turn it off in the app's menu before uninstalling,
# or remove it under System Settings → General → Login Items.

tccutil reset Accessibility "$BUNDLE_ID"
tccutil reset ScreenCapture "$BUNDLE_ID"
# Settings include the trial start date, license key and shortcuts, so this also restarts the trial.
defaults delete "$BUNDLE_ID" 2>/dev/null && echo "Deleted settings"
rm -rf "$HOME/Library/Caches/$BUNDLE_ID" "$HOME/Library/Saved Application State/$BUNDLE_ID.savedState"

if [[ -d /Applications/Snappy.app ]]; then
    rm -rf /Applications/Snappy.app
    echo "Removed /Applications/Snappy.app"
fi

if [[ "${1:-}" == "--all" ]]; then
    rm -rf build .build
    echo "Removed build/ and .build/"
fi

echo "Done."
