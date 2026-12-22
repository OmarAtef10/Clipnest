#!/bin/zsh
# Runs the app with made-up clips: presses its keys, checks the results and saves a picture of every screen.
# Usage: tools/demo.sh <empty folder>
OUT="$1/demo.log"; mkdir -p "$1"; : > "$OUT"
perl -e 'alarm 50; exec @ARGV' open -n -g -W --stdout "$OUT" --stderr /dev/null build/Clipnest.app --args --demo "$1"
cat "$OUT"
grep -q "demo done" "$OUT" && ! grep -q "^FAIL" "$OUT"
