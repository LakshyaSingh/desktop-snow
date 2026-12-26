#!/bin/bash
# Builds the app and packs it into build.noindex/Desktop-Snow-<version>.dmg.
# Finder lays out the window, so macOS may ask to let Terminal control it.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh --no-install
APP="build.noindex/Desktop Snow.app"; NAME="Desktop Snow"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
OUT="build.noindex/Desktop-Snow-$VERSION.dmg"; STAGE="build.noindex/dmg"
# Finder stores the working image's path inside the finished one, so it lives
# somewhere that says nothing about you.
WORK=$(mktemp -d /tmp/desktop-snow.XXXXXX); RAW="$WORK/raw.dmg"
[ -d "/Volumes/$NAME" ] && { echo "Eject the disk named \"$NAME\" first."; exit 1; }
rm -rf "$STAGE" "$OUT"; mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/"; ln -s /Applications "$STAGE/Applications"
swiftc -O art/dmg-background.swift -o build.noindex/dmg-background
build.noindex/dmg-background "$STAGE/.background/background.tiff"
hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RAW"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$RAW"
trap 'hdiutil detach -quiet "/Volumes/$NAME" 2>/dev/null || true; rm -rf "$WORK"' EXIT
osascript <<SCRIPT
tell application "Finder"
  tell disk "$NAME"
    open
    set w to container window
    set current view of w to icon view
    set toolbar visible of w to false
    set statusbar visible of w to false
    set bounds of w to {240, 160, 880, 608}
    set o to icon view options of w
    set arrangement of o to not arranged
    set icon size of o to 112
    set text size of o to 13
    set background picture of o to file ".background:background.tiff"
    set position of item "$NAME.app" to {172, 205}
    set position of item "Applications" to {468, 205}
    update without registering applications
    delay 1
    close
  end tell
end tell
SCRIPT
sync; hdiutil detach -quiet "/Volumes/$NAME"
hdiutil convert -quiet "$RAW" -format ULFO -o "$OUT"
rm -rf "$STAGE"
# Make sure of it before anyone publishes this.
MNT="$WORK/check"; mkdir "$MNT"; hdiutil attach -quiet -readonly -nobrowse -mountpoint "$MNT" "$OUT"
# The project's own web address, used by the update check, is meant to be there.
if find "$MNT/.DS_Store" "$MNT/$NAME.app" -type f -exec cat {} + | LC_ALL=C sed -E 's#github\.com/(repos/)?LakshyaSingh/desktop-snow##g' | LC_ALL=C grep -aciF "$(id -un)" >/dev/null; then LEAK=1; fi
hdiutil detach -quiet "$MNT"
[ -z "${LEAK:-}" ] || { rm -f "$OUT"; echo "Your user name is inside the image, so it was deleted."; exit 1; }
# Sign it, so the app can install it by itself. Only the project's owner has the key.
KEY="${SNOW_KEY:-$HOME/Library/Application Support/Desktop Snow Signing/update-key.txt}"
if [ -f "$KEY" ]; then
  swiftc -O tools/sign-update.swift -o build.noindex/sign-update
  PUBLIC=$(build.noindex/sign-update sign "$KEY" "$OUT" "$VERSION")
  grep -qF "\"$PUBLIC\"" Sources/Updater.swift || { rm -f "$OUT.sig"; echo "This key isn't the one in Sources/Updater.swift."; exit 1; }
  echo "Signed $OUT.sig"
else echo "No signing key, so apps can't install this by themselves."; fi
echo "Made $OUT"
