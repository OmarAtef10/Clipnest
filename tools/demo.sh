#!/bin/zsh
# Runs the app with made-up clips: presses its keys, checks the results and saves a picture of every screen.
# Usage: tools/demo.sh <empty folder>. Run ./build.sh first.
# It runs a copy under its own id. With the real id, macOS would take the copy for the installed app
# and open that at login instead.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
OUT="$1/demo.log"; mkdir -p "$1"; : > "$OUT"
COPY="$(mktemp -d)/Clipnest.app"
trap '"$LSREGISTER" -u "$COPY" 2>/dev/null; rm -rf "${COPY:h}"' EXIT
cp -R "${0:A:h}/../build/Clipnest.app" "$COPY"
/usr/libexec/PlistBuddy -c "Set CFBundleIdentifier local.clipnest.test" "$COPY/Contents/Info.plist"
codesign --force --sign - "$COPY" 2>/dev/null
perl -e 'alarm 50; exec @ARGV' open -n -g -W --stdout "$OUT" --stderr /dev/null "$COPY" --args --demo "${1:A}"
cat "$OUT"
grep -q "demo done" "$OUT" && ! grep -q "^FAIL" "$OUT"
