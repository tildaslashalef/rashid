#!/bin/bash
# Builds Vendor/ghostty-vt.xcframework, the terminal state library, from the
# commit Support/vt.env pins. Does nothing when that build is already there.
#
#   scripts/vt.sh [--force]
#
# Needs Zig 0.17 (https://ziglang.org/download) and Xcode. The first build
# takes a few minutes.
# VT_SOURCE  a local clone of ghostty to build instead of downloading one;
#            it must be at the pinned commit.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
# shellcheck source=../Support/vt.env
source Support/vt.env

out="Vendor/ghostty-vt.xcframework"
stamp="Vendor/ghostty-vt.commit"
if [[ "${1:-}" != --force && -d "$out" && "$(cat "$stamp" 2>/dev/null || true)" == "$VT_COMMIT" ]]; then
    exit 0
fi

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
command -v zig >/dev/null || { echo "zig is not installed: libghostty-vt $VT_VERSION needs Zig 0.17" >&2; exit 1; }

source_dir="${VT_SOURCE:-build/ghostty}"
if [[ ! -d "$source_dir/.git" ]]; then
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$VT_TAG" "$VT_REPOSITORY" "$source_dir"
fi
commit="$(git -C "$source_dir" rev-parse HEAD)"
if [[ "$commit" != "$VT_COMMIT" ]]; then
    echo "$source_dir is at $commit, not the $VT_COMMIT Support/vt.env pins" >&2
    exit 1
fi

(cd "$source_dir" && zig build -Demit-lib-vt -Doptimize=ReleaseFast)

# The headers, with the module map Swift imports them by.
headers="$(mktemp -d)"
trap 'rm -rf "$headers"' EXIT
cp -R "$source_dir/zig-out/include/ghostty" "$headers/ghostty"
cat > "$headers/module.modulemap" <<'EOF'
module GhosttyVt {
    header "ghostty/vt.h"
    export *
}
EOF

mkdir -p Vendor
rm -rf "$out"
xcodebuild -create-xcframework -library "$source_dir/zig-out/lib/libghostty-vt.a" -headers "$headers" -output "$out" >/dev/null
cp "$source_dir/LICENSE" Vendor/ghostty-LICENSE
echo "$VT_COMMIT" > "$stamp"
echo "built $out ($VT_VERSION)"
