#!/bin/bash
# Builds "Desktop Snow.app" for Apple silicon and Intel, macOS 14 and later, and
# installs it into ~/Applications. With --no-install it only builds.
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Desktop Snow.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun actool AppIcon.icon --compile "$APP/Contents/Resources" --platform macosx --minimum-deployment-target 14.0 --app-icon AppIcon --output-partial-info-plist build/icon-partial.plist >/dev/null
cp art/sprites/*.png art/tree/*.png art/sounds/*.m4a art/ice/*.png art/snowman/*.png "$APP/Contents/Resources/"
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$arch-apple-macosx14.0" -parse-as-library Sources/*.swift -o "build/DesktopSnow-$arch" &
done
wait
lipo -create build/DesktopSnow-arm64 build/DesktopSnow-x86_64 -output "$APP/Contents/MacOS/DesktopSnow"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Desktop Snow</string>
  <key>CFBundleDisplayName</key><string>Desktop Snow</string>
  <key>CFBundleIdentifier</key><string>local.desktopsnow</string>
  <key>CFBundleExecutable</key><string>DesktopSnow</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.10.2</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
[ "${1:-}" = "--no-install" ] && { echo "Built $APP"; exit 0; }
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Desktop Snow.app"
cp -R "$APP" "$HOME/Applications/"
echo "Installed to ~/Applications/Desktop Snow.app"
