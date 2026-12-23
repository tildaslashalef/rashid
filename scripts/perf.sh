#!/bin/bash
# Times Rashid: reading big logs and JSON, drawing a screen of Arabic,
# finding a word in a long history, and memory (Sources/RashidBench). The
# files it reads are made here, the same every time; they and the results
# stay in build/perf.
#
#   scripts/perf.sh                     this version
#   scripts/perf.sh --against <commit>  and an earlier one, in turns. Numbers
#                                       only mean something beside others from
#                                       the same Mac on the same day.
#   scripts/perf.sh --app               also prints the files in the real app,
#                                       a development build in a window
#
# --rounds <n>   how often to measure (3); the middle one counts
# --size <mb>    how big the biggest files are (200)
set -euo pipefail

against="" app=false rounds=3 size=200
while [[ $# -gt 0 ]]; do
    case "$1" in
        --against) against="${2:?--against needs a commit}"; shift ;;
        --rounds) rounds="${2:?--rounds needs a number}"; shift ;;
        --size) size="${2:?--size needs a number of megabytes}"; shift ;;
        --app) app=true ;;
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

bench="$(build "$root")"
if [[ ! -f "$data/done" ]]; then
    "$bench" data "$data" "$size"
    touch "$data/done"
fi

old=""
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
fi

now="$perf/now.txt" past="$perf/before.txt"
: > "$now"
: > "$past"
for ((round = 1; round <= rounds; round++)); do
    echo "round $round of $rounds" >&2
    # Whichever goes first in a round is a little slower.
    if [[ -n "$old" ]] && ((round % 2 == 0)); then "$old" measure "$data" >> "$past"; fi
    "$bench" measure "$data" >> "$now"
    if [[ -n "$old" ]] && ((round % 2 == 1)); then "$old" measure "$data" >> "$past"; fi
done

if [[ "$app" == true ]]; then
    scripts/bundle.sh > /dev/null
    result="$perf/app.txt" steps="$perf/steps.txt"
    rm -f "$result"
    files=""
    for name in server.log server-color.log records.json one-line.json; do files+=" '$data/$name'"; done
    printf 'wait 1\ntype %s\nkey enter\nwait 600\nquit\n' "'$bench' print$files > '$result.part'; mv '$result.part' '$result'" > "$steps"
    build/Rashid.app/Contents/MacOS/Rashid --script "$steps" > /dev/null &
    pid=$!
    trap 'kill "$pid" 2>/dev/null || true' EXIT
    for _ in $(seq 1 600); do
        if [[ -f "$result" ]] || ! kill -0 "$pid" 2>/dev/null; then break; fi
        sleep 0.5
    done
    [[ -f "$result" ]] || { echo "the app printed nothing" >&2; exit 1; }
    cat "$result" >> "$now"
    printf 'app: memory after that\t%s\tMB\n' "$(( $(ps -o rss= -p "$pid") / 1024 ))" >> "$now"
fi

echo
if [[ -n "$old" ]]; then "$bench" report "$now" "$past"; else "$bench" report "$now"; fi
