#!/bin/sh
# Builds "Stand Reminder.app" next to this script. "./build.sh install" also copies it to /Applications and opens it.
# VERSION=1.2.0 ./build.sh sets the version shown in Finder (the release workflow takes it from the tag).
set -e
cd "$(dirname "$0")"
app="Stand Reminder.app"
version="${VERSION:-0.0.0}"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
mkdir -p "$app/Contents/Resources"
# One universal binary for Apple silicon and Intel Macs, running on macOS 14 and later.
build="$(mktemp -d)"
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos14.0" main.swift tests.swift screenshots.swift -o "$build/StandReminder-$arch"
done
lipo -create "$build/StandReminder-arm64" "$build/StandReminder-x86_64" -o "$app/Contents/MacOS/StandReminder"
"$app/Contents/MacOS/StandReminder" --self-test
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Stand Reminder</string>
  <key>CFBundleIdentifier</key><string>com.mohamadadithya.stand-reminder</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>StandReminder</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
iconset="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$iconset"
swift icon.swift "$iconset/icon_512x512@2x.png"
for px in 16 32 128 256 512; do
  sips -z $px $px "$iconset/icon_512x512@2x.png" --out "$iconset/icon_${px}x${px}.png" >/dev/null
  sips -z $((px * 2)) $((px * 2)) "$iconset/icon_512x512@2x.png" --out "$iconset/icon_${px}x${px}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
echo "Built: $(pwd)/$app"

if [ "$1" = "install" ]; then
  pkill -x StandReminder || true
  rm -rf "/Applications/$app"
  ditto "$app" "/Applications/$app"
  open "/Applications/$app"
  echo "Installed: /Applications/$app"
fi
