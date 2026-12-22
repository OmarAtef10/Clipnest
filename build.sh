#!/bin/zsh
# Builds build/Clipnest.app. Signs with the local certificate if you have it, so macOS keeps the paste permission
# between builds. Without it the app still works, but the permission has to be given again after each build.
set -e
cd "$(dirname "$0")"
NAME=Clipnest
# The version is the latest git tag, unless the release action passes one.
VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')}"
VERSION="${VERSION:-0.0.0}"
IDENTITY="Clipboard App Local Signing"
security find-identity -p codesigning | grep -q "$IDENTITY" || IDENTITY="-"

swift build -c release --product "$NAME" 2>&1 | grep -vE "ld: warning: search path|^$"
[ ${pipestatus[1]} -eq 0 ]
APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/$NAME" "$APP/Contents/MacOS/"
cp Resources/* shared/trackers.json "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.clipnest</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign "$IDENTITY" "$APP" 2>/dev/null
codesign --verify --strict "$APP"
echo "Built $APP $VERSION, signed with: $IDENTITY"
