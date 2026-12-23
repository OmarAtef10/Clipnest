#!/bin/zsh
# Builds the app and puts it in Applications, replacing the version there. Clips and settings stay.
set -e
cd "$(dirname "$0")/.."
./build.sh
pkill -x Clipnest && sleep 1 || true
rm -rf /Applications/Clipnest.app
# Moved, not copied: two apps with the same id would confuse macOS about which one to open at login.
mv build/Clipnest.app /Applications/
open /Applications/Clipnest.app
echo "Installed and started /Applications/Clipnest.app"
