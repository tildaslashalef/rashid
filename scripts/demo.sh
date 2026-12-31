#!/bin/bash
# Records the README's demo: docs/media/demo.gif, from a real Rashid that goes
# through Support/demo/steps.txt with the notes beside it. Also draws the
# README's icon, docs/media/icon.png.
#
#   scripts/demo.sh
#
# The app is a copy in build/demo with its own settings, and its shell reads
# Support/demo/config.fish, so nothing of the user's shows. The notes are read in
# /tmp/rosetta, which is gone afterwards. It opens a window but doesn't take
# the keyboard. Needs ffmpeg and bat (brew install ffmpeg bat), fish as the login
# shell, and the permission to record the screen for the terminal this runs in.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
for tool in ffmpeg fish bat; do
    command -v "$tool" >/dev/null || { echo "$tool is not installed" >&2; exit 1; }
done

scripts/bundle.sh
work="$root/build/demo" notes=/tmp/rosetta
# A plain mkdir: a folder that is there already is somebody's.
mkdir "$notes"
trap 'rm -rf "$notes"' EXIT
rm -rf "$work"
mkdir -p "$work/config/fish" "$work/data" docs/media
cp -R build/Rashid.app "$work/Rashid.app"
cp Support/demo/config.fish "$work/config/fish/config.fish"
cp Support/demo/notes/* "$notes/"
echo '{ "appearance.theme": "dark", "terminal.fontSize": 15, "notifications.shows": false, "general.asksBeforeClosing": false }' > "$work/data/settings.json"

# A few commits to look at, by nobody.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
git -C "$notes" init -q -b main
for change in "docs: start the notes on the stone" "docs: add the three scripts" "fix: the year Champollion read it" "docs: a timeline of ancient Egypt" "feat: tell the story of the key"; do
    git -C "$notes" add . && git -C "$notes" -c user.name=Demo -c user.email=demo@example.com commit -q --allow-empty -m "$change"
done

swiftc -O -swift-version 6 -o "$work/record" scripts/demo.swift
XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/shell" "$work/record" "$work/Rashid.app/Contents/MacOS/Rashid" Support/demo/steps.txt "$work/demo.mkv"

# One palette for all of it, and only what changed in each frame. Without
# dithering: it would put dots around the letters.
ffmpeg -y -v error -i "$work/demo.mkv" -filter_complex \
    "split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" docs/media/demo.gif
sips -Z 320 "build/icon/Rashid.iconset/icon_256x256@2x.png" --out docs/media/icon.png >/dev/null
ls -l docs/media | awk 'NR > 1 { printf "docs/media/%s %.1f MB\n", $9, $5 / 1e6 }'
