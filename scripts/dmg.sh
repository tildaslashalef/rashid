#!/bin/bash
# Builds build/Rashid-<version>.dmg from build/Rashid.app: a styled window with
# a background, the app, and a link to Applications.
#
#   scripts/bundle.sh --release && scripts/dmg.sh
#
# Laying out the window drives Finder through AppleScript; the first run
# asks to allow the terminal to control Finder.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == *CommandLineTools* && -d /Applications/Xcode.app ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

app="build/Rashid.app"
[[ -d "$app" ]] || { echo "no $app: run scripts/bundle.sh --release first" >&2; exit 1; }
if [[ "$(/usr/libexec/PlistBuddy -c "Print :RashidDevelopment" "$app/Contents/Info.plist" 2>/dev/null || true)" == true ]]; then
    echo "$app is a development bundle, which keeps its settings in build/: run scripts/bundle.sh --release first" >&2
    exit 1
fi

version="$(tr -d '[:space:]' < VERSION)"
volume="Rashid $version"
out="build/Rashid-$version.dmg"
work="$(mktemp -d)"
mount=""
device=""
trap '[[ -n "$device" ]] && hdiutil detach -quiet "$device" 2>/dev/null; rm -rf "$work"' EXIT

stage="$work/stage"
mkdir -p "$stage/.background"
ditto "$app" "$stage/Rashid.app"
ln -s /Applications "$stage/Applications"

swift scripts/dmg-background.swift "$work/background.png" 1
swift scripts/dmg-background.swift "$work/background@2x.png" 2
tiffutil -cathidpicheck "$work/background.png" "$work/background@2x.png" -out "$stage/.background/background.tiff" >/dev/null 2>&1

# Laid out under a name no other disk has: Finder finds a disk by its
# name, and another "Rashid <version>" mounted (an image opened earlier)
# would get the layout instead. Renamed to "$volume" once laid out.
layout="Rashid layout $$"
hdiutil create -quiet -volname "$layout" -srcfolder "$stage" -fs HFS+ -format UDRW -ov "$work/rw.dmg"
# Mounted under /Volumes, where Finder can see it.
attached="$(hdiutil attach -readwrite -noverify -noautoopen "$work/rw.dmg" 2>/dev/null | grep '/Volumes/')"
mount="$(awk -F '\t' '{ print $NF }' <<< "$attached")"
# Detached by device: the rename below moves the mount point.
device="$(awk '{ print $1 }' <<< "$attached")"

# Finder records the layout in the volume's .DS_Store.
osascript <<EOF
tell application "Finder"
    set theDisk to disk "$layout"
    open theDisk
    set theWindow to container window of theDisk
    set current view of theWindow to icon view
    set toolbar visible of theWindow to false
    set statusbar visible of theWindow to false
    -- The bounds include the title bar; the content below it is 640×400.
    set the bounds of theWindow to {200, 120, 840, 548}
    set theOptions to icon view options of theWindow
    set arrangement of theOptions to not arranged
    set icon size of theOptions to 128
    set text size of theOptions to 13
    set background picture of theOptions to file ".background:background.tiff" of theDisk
    set position of item "Rashid.app" of theWindow to {170, 190}
    set position of item "Applications" of theWindow to {470, 190}
    update theDisk without registering applications
    delay 1
    close theWindow
end tell
EOF

chmod -Rf go-w "$mount" || true
diskutil rename "$mount" "$volume" >/dev/null
sync
hdiutil detach -quiet "$device"
device=""
rm -f "$out"
hdiutil convert -quiet "$work/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$out"
echo "built $out"
