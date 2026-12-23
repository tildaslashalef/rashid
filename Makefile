# Shortcuts over scripts/: the scripts stay the source of truth, and each
# target says which one it runs.
#
#   make check      build and test
#   make perf       times reading, drawing, finding, memory, starting and typing
#                   (ARGS="--no-window", ARGS="--against HEAD~1")
#   make run        a development build, run
#   make release    build/Rashid.app as a release bundle
#   make dmg        build/Rashid-<version>.dmg from a fresh release bundle
#   make install    a fresh release bundle, put in place of the installed
#                   Rashid (APP, default /Applications/Rashid.app), and opened
#   make vt         the terminal library, from the source Support/vt.env pins
#   make brand      SVGs and a sheet of the icons, in build/brand
#   make demo       the README's icon and demo, in docs/media, recorded from
#                   the app (needs ffmpeg, bat, and fish as the login shell)
#
# SIGN_IDENTITY passes through to scripts/bundle.sh.

SHELL := /bin/bash
.SHELLFLAGS := -euo pipefail -c

DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
export DEVELOPER_DIR

APP ?= /Applications/Rashid.app
ARGS ?=
VERSION := $(shell tr -d '[:space:]' < VERSION)
VT := Vendor/ghostty-vt.xcframework

.PHONY: help build test check perf run bundle release dmg install vt brand demo clean

help:
	@sed -n '4,17p' Makefile | sed 's/^# \{0,1\}//'

$(VT):
	scripts/vt.sh

vt:
	scripts/vt.sh

build: $(VT)
	swift build

test: $(VT)
	swift test

check: build test

perf: $(VT)
	scripts/perf.sh $(ARGS)

run:
	scripts/run.sh $(if $(ARGS),-- $(ARGS))

# A development bundle: keeps its settings in build/data.
bundle:
	scripts/bundle.sh

release:
	scripts/bundle.sh --release

dmg: release
	scripts/dmg.sh
	@echo "build/Rashid-$(VERSION).dmg"

# Quits the installed Rashid, which asks first when programs are running in
# it, waits for it to go, then swaps the bundle in with ditto so the
# signature stays intact.
install: release
	if pgrep -qf "^$(APP)/Contents/MacOS/Rashid"; then osascript -e 'quit app "$(APP)"' 2>/dev/null || true; fi
	for _ in $$(seq 1 60); do pgrep -qf "^$(APP)/Contents/MacOS/Rashid" || break; sleep 0.5; done
	if pgrep -qf "^$(APP)/Contents/MacOS/Rashid"; then echo "Rashid is still running; quit it and retry" >&2; exit 1; fi
	rm -rf "$(APP).old"
	if [[ -d "$(APP)" ]]; then mv "$(APP)" "$(APP).old"; fi
	ditto build/Rashid.app "$(APP)"
	rm -rf "$(APP).old"
	open "$(APP)"
	@echo "installed Rashid $(VERSION) at $(APP)"

brand:
	swift build --product RashidRender
	.build/debug/RashidRender brand build/brand

demo: $(VT)
	scripts/demo.sh

clean:
	rm -rf .build build/Rashid.app build/Rashid-*.dmg
