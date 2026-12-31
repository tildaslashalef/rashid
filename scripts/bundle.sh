#!/bin/bash
# Builds build/Rashid.app: the release binary, the icon, Info.plist, and a
# signature.
#
#   scripts/bundle.sh [--release]
#
# By default a development bundle: its Info.plist says RashidDevelopment,
# and it keeps its settings in build/data (AppData), so running it writes
# nothing to ~/Library. scripts/run.sh bundles and runs it.
# --release      a bundle to install and ship. scripts/dmg.sh takes only
#                this kind.
# SIGN_IDENTITY  the certificate to sign with. Default the keychain's
#                "Apple Development" certificate (Xcode makes one for a free
#                Apple ID's Personal Team): a stable signature, so the
#                permissions given to Rashid survive rebuilds and renewals.
#                Else "-" (ad hoc).
set -euo pipefail

release=false
while [[ $# -gt 0 ]]; do
    case "$1" in
        --release) release=true ;;
        *) echo "unknown option $1" >&2; exit 1 ;;
    esac
    shift
done

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

# SwiftUI's macros ship with Xcode, not the Command Line Tools.
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p)" == *CommandLineTools* && -d /Applications/Xcode.app ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

[[ -d Vendor/ghostty-vt.xcframework ]] || scripts/vt.sh

version="$(tr -d '[:space:]' < VERSION)"
source Support/vt.env
build="$(git rev-list --count HEAD 2>/dev/null || echo 0)"

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    # By hash: a renewal can leave two certificates with the same name.
    SIGN_IDENTITY="$(security find-identity -p codesigning 2>/dev/null |
        awk '/"Apple Development: /{print $2; exit}')"
    SIGN_IDENTITY="${SIGN_IDENTITY:--}"
fi

swift build -c release --arch arm64 --product Rashid
swift build -c release --arch arm64 --product RashidRender
bin="$(swift build -c release --arch arm64 --show-bin-path)"

# The icon is drawn by the mark's own code (RashidBrand).
icon="build/icon"
rm -rf "$icon"
"$bin/RashidRender" icon "$icon"
iconutil --convert icns --output "$icon/Rashid.icns" "$icon/Rashid.iconset"

app="build/Rashid.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/bin" "$app/Contents/Resources/Fonts"
cp "$bin/Rashid" "$app/Contents/MacOS/Rashid"
cp "$icon/Rashid.icns" "$app/Contents/Resources/Rashid.icns"
cp Support/rashid "$app/Contents/Resources/bin/rashid"
cp -R Support/shell "$app/Contents/Resources/shell"
cp Support/fonts/*.ttf Support/fonts/LICENSE.txt "$app/Contents/Resources/Fonts/"
cp LICENSE THIRD_PARTY_NOTICES.md CHANGELOG.md "$app/Contents/Resources/"
sed -e "s/__VERSION__/$version/" -e "s/__BUILD__/$build/" -e "s/__TERMINAL__/$VT_VERSION (${VT_COMMIT:0:9})/" Support/Info.plist > "$app/Contents/Info.plist"
if [[ "$release" == false ]]; then
    /usr/libexec/PlistBuddy -c "Add :RashidDevelopment bool true" "$app/Contents/Info.plist"
fi
printf 'APPL????' > "$app/Contents/PkgInfo"

codesign --force --options runtime --timestamp=none \
    --entitlements Support/Rashid.entitlements \
    --sign "$SIGN_IDENTITY" "$app"
codesign --verify --strict "$app"

kind=release
if [[ "$release" == false ]]; then kind="development, data in build/data"; fi
echo "built $app $version ($build, $kind), signed by ${SIGN_IDENTITY/#-/ad hoc}"
