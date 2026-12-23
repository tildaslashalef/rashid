#!/bin/bash
# Runs Rashid's development build: quits the development Rashid, bundles
# build/Rashid.app (scripts/bundle.sh, a development bundle), and opens it.
# Its settings stay in build/data. An installed Rashid keeps running.
#
#   scripts/run.sh [--no-build] [-- <Rashid's launch flags>]
#   scripts/run.sh --no-build -- --script steps.txt
#
# --no-build   open the bundle as it is
#
# Its settings are a plist, read and written by path:
#   defaults read "$PWD/build/data/dev.nuclis.rashid"
set -euo pipefail

build=true
args=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --no-build) build=false ;;
        --) shift; args=("$@"); break ;;
        *) echo "unknown option $1 (Rashid's own flags go after --)" >&2; exit 1 ;;
    esac
    shift
done

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
app="$root/build/Rashid.app"

pkill -f "^$app/Contents/MacOS/Rashid" 2>/dev/null || true
for _ in $(seq 1 20); do
    pgrep -qf "^$app/Contents/MacOS/Rashid" || break
    sleep 0.2
done

if [[ "$build" == true ]]; then scripts/bundle.sh; fi
[[ -d "$app" ]] || { echo "no $app: run without --no-build" >&2; exit 1; }
if [[ "$(/usr/libexec/PlistBuddy -c "Print :RashidDevelopment" "$app/Contents/Info.plist" 2>/dev/null || true)" != true ]]; then
    echo "$app is a release bundle; its settings would go to ~/Library. Run without --no-build." >&2
    exit 1
fi

if [[ ${#args[@]} -gt 0 ]]; then
    open -n "$app" --args "${args[@]}"
else
    open -n "$app"
fi
echo "Rashid is running; its settings are in build/data"
