#!/bin/zsh
# Packs build/Clipnest.app into build/Clipnest.dmg, next to a shortcut to Applications. Run ./build.sh first.
set -e
cd "$(dirname "$0")/.."
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R build/Clipnest.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
# On build machines the disk image tool is sometimes busy for a moment.
for attempt in 1 2 3; do
  hdiutil create -volname Clipnest -srcfolder "$STAGE" -format UDZO -ov -quiet build/Clipnest.dmg && break
  [ $attempt -lt 3 ] || exit 1
  sleep 5
done
echo "Made build/Clipnest.dmg ($(du -h build/Clipnest.dmg | cut -f1 | tr -d ' '))"
