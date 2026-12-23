#!/bin/bash
# Builds "Desktop Snow.app" and installs it into ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Desktop Snow.app"
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun actool AppIcon.icon --compile "$APP/Contents/Resources" --platform macosx --minimum-deployment-target 14.0 --app-icon AppIcon --output-partial-info-plist build/icon-partial.plist >/dev/null
cp art/sprites/*.png art/sounds/*.m4a art/ice/*.png "$APP/Contents/Resources/"
swiftc -O -swift-version 5 -parse-as-library Sources/*.swift -o "$APP/Contents/MacOS/DesktopSnow" -framework AppKit -framework QuartzCore -framework ServiceManagement -framework SwiftUI -framework Vision -framework IOKit
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Desktop Snow</string>
  <key>CFBundleDisplayName</key><string>Desktop Snow</string>
  <key>CFBundleIdentifier</key><string>local.desktopsnow</string>
  <key>CFBundleExecutable</key><string>DesktopSnow</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.4</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Desktop Snow.app"
cp -R "$APP" "$HOME/Applications/"
echo "Installed to ~/Applications/Desktop Snow.app"
