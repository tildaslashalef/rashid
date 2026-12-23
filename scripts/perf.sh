#!/bin/bash
# Times Rashid (Sources/RashidBench, and the app itself in a window): reading
# big logs, JSON and a full-screen program, drawing a screen of Arabic, finding
# a word in a long history, memory, starting, and the delay between a key and
# its letter. The files it reads are made here, the same every time; they and
# the results stay in build/perf.
#
#   scripts/perf.sh                     this version
#   scripts/perf.sh --against <commit>  and an earlier one, in turns. Numbers
#                                       only mean something beside others from
#                                       the same Mac on the same day.
#
# --rounds <n>   how often to measure (3); the middle one counts
# --size <mb>    how big the biggest files are (200)
# --no-window    without the app. Else it opens a window over the others for
#                about 20 seconds in each round, without taking the keyboard;
#                leave it uncovered.
set -euo pipefail

against="" window=true rounds=3 size=200
while [[ $# -gt 0 ]]; do
    case "$1" in
        --against) against="${2:?--against needs a commit}"; shift ;;
        --rounds) rounds="${2:?--rounds needs a number}"; shift ;;
        --size) size="${2:?--size needs a number of megabytes}"; shift ;;
        --no-window) window=false ;;
        *) echo "unknown option $1" >&2; exit 1 ;;
    esac
    shift
done

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
[[ -d Vendor/ghostty-vt.xcframework ]] || scripts/vt.sh

perf="$root/build/perf"
data="$perf/data-$size"
mkdir -p "$perf"

# Builds the measuring tool of a checkout and says where it is.
build() {
    swift build --package-path "$1" -c release --arch arm64 --product RashidBench >&2 || return 1
    echo "$(swift build --package-path "$1" -c release --arch arm64 --show-bin-path)/RashidBench"
}

# Bundles the app of a checkout, as a copy with settings of its own.
bundle() {
    "$1/scripts/bundle.sh" >&2 || return 1
    rm -rf "$2"
    mkdir -p "$2/data"
    cp -R "$1/build/Rashid.app" "$2/Rashid.app"
    echo '{ "notifications.shows": false }' > "$2/data/settings.json"
}

bench="$(build "$root")"
# Another name when there are other files to make.
if [[ ! -f "$data/done-2" ]]; then
    "$bench" data "$data" "$size"
    touch "$data/done-2"
fi
if [[ "$window" == true ]]; then bundle "$root" "$perf/app-now"; fi

old="" oldWindow=false
if [[ -n "$against" ]]; then
    commit="$(git rev-parse --verify "$against^{commit}")"
    git cat-file -e "$commit:Sources/RashidBench/main.swift" 2>/dev/null || { echo "$against has no RashidBench to compare with" >&2; exit 1; }
    before="$perf/before"
    if [[ -d "$before" ]]; then
        git -C "$before" checkout --quiet --detach "$commit"
    else
        git worktree prune
        git worktree add --quiet --detach "$before" "$commit"
    fi
    ln -sfn "$root/Vendor" "$before/Vendor"
    old="$(build "$before")"
    if [[ "$window" == true && -f "$before/Sources/Rashid/FrameClock.swift" ]]; then
        bundle "$before" "$perf/app-before"
        oldWindow=true
    fi
fi

# What the app does in its window. The shell starts without the user's own
# files, and what is typed goes to a program that does nothing with it, so that
# only Rashid is measured.
mkdir -p "$perf/empty"
steps="$perf/steps.txt"
{
    printf 'size 1100 760\nwait 2\nraise\nwait 1\nstartup\n'
    # Core Animation starts to draw with the GPU after some 50 pictures, which
    # takes it 35 ms once. So the first flood doesn't count.
    printf "flood warm-up cat '%s'\n" "$data/server.log"
    for name in server.log records.json full-screen.txt; do
        printf "flood %s '%s' print '%s' >> '%s'\n" "$name" "$bench" "$data/$name" "$perf/speed.txt"
    done
    printf 'type head -2 > /dev/null\nkey enter\nwait 0.5\n'
    printf 'delay English %s\nkey enter\nwait 0.3\n' "the quick brown fox jumps over the lazy dog and then runs all the way home again"
    printf 'delay Arabic %s\nkey enter\nwait 0.3\n' "القاهرة مدينة لا تنام على ضفاف النيل والقطار يصل في موعده كل صباح إلى الإسكندرية"
    printf 'quit\n'
} > "$steps"

# One round of a version: its tool, its app or nothing, and the results.
measure() {
    "$1" measure "$data" >> "$3"
    [[ -n "$2" ]] || return 0
    : > "$perf/speed.txt"
    XDG_CONFIG_HOME="$perf/empty" ZDOTDIR="$perf/empty" "$2/Rashid.app/Contents/MacOS/Rashid" --script "$steps" > "$perf/window.txt" &
    pid=$!
    trap 'kill "$pid" 2>/dev/null || true' EXIT
    for _ in $(seq 1 180); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    if kill -0 "$pid" 2>/dev/null; then echo "the app didn't finish" >&2; exit 1; fi
    wait "$pid" || { echo "the app stopped with an error" >&2; exit 1; }
    trap - EXIT
    sed '/warm-up/,+1d' "$perf/window.txt" >> "$3"
    cat "$perf/speed.txt" >> "$3"
}

now="$perf/now.txt" past="$perf/before.txt"
: > "$now"
: > "$past"
nowApp="" oldApp=""
if [[ "$window" == true ]]; then nowApp="$perf/app-now"; fi
if [[ "$oldWindow" == true ]]; then oldApp="$perf/app-before"; fi
for ((round = 1; round <= rounds; round++)); do
    echo "round $round of $rounds" >&2
    # Whichever goes first in a round is a little slower.
    if [[ -n "$old" ]] && ((round % 2 == 0)); then measure "$old" "$oldApp" "$past"; fi
    measure "$bench" "$nowApp" "$now"
    if [[ -n "$old" ]] && ((round % 2 == 1)); then measure "$old" "$oldApp" "$past"; fi
done

echo
echo "$(sysctl -n machdep.cpu.brand_string), macOS $(sw_vers -productVersion), $(date +%Y-%m-%d), $(git rev-parse --short HEAD)$(git diff --quiet HEAD || echo " with changes")"
if [[ -n "$old" ]]; then "$bench" report "$now" "$past"; else "$bench" report "$now"; fi
