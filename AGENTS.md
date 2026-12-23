# AGENTS.md — Rashid

Instructions for coding agents working in this repository.

If `AGENTS.local.md` exists, read it first; it is gitignored and holds this
machine's private notes.

## What this is

Rashid is a macOS terminal in Swift (AppKit and SwiftUI) whose Arabic text is
right. It is for developers who work in English and also write and read
Arabic: the interface is English, left to right; the content is any mix.

- `RashidCore`: the session (PTY, libghostty-vt) and the Arabic layer. No views.
- `Rashid`: the app: window, tabs, panes, command panel, settings.
- `RashidBrand`, `RashidRender`: the mark, drawn in code, and the icon files.
- `CSheenBidi`: UAX #9, vendored; `CPty`: fork and exec.

## The documents

`docs/` is the source of truth: [SPEC.md](docs/SPEC.md) for what Rashid does,
[DESIGN.md](docs/DESIGN.md) for how it looks and feels,
[ARCHITECTURE.md](docs/ARCHITECTURE.md) for how it is built and why. Read the one
your change is about first. A change in behavior, look or structure changes its
document in the same commit, and what a user notices goes into `CHANGELOG.md`,
which the app shows as What's New.

The version stays `1.0.0-preview.N` until the user says it is stable.

## Rules

- **Nothing depends on which program runs.** No program names, no special
  cases for a shell or an agent. Only what the terminal protocol says.
- **The grid never changes.** Programs see the cells they wrote. The Arabic
  layer only decides where and how a row's cells are drawn (`LineOrder`,
  `RowShape`), and maps clicks, selections and arrow keys back.
- **Copied text is the original text**, in reading order, with its diacritics.
- **Every action is in `Action`** (`Actions.swift`): its title, its shortcut,
  its place in the menus and the command panel come from there.
- Interface text is plain English. Every icon button has a tooltip with its
  shortcut.
- The library in `Vendor/` is built from the commit `Support/vt.env` pins,
  without patches.
- Mockups, screenshots and working notes stay out of the repository. Only the
  README's icon and demo are in it (`docs/media`), and `make demo` makes both.
- Swift 6 language mode, strict concurrency. No new third-party dependency
  without the user's agreement.
- Commits: [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/),
  one coherent, built step each. No co-author or other trailers. Push only on
  the user's word.
- Before a commit: `make check`, and for a change that shows, a picture of the
  running app looked at, not assumed.

## The Arabic layer

- `LineOrder` joins wrapped rows, keeps columns apart (box rules, ` | `, two
  or more spaces), separates the prompt from the input (OSC 133; the session
  marks the input itself for shells that don't), and leaves markers, line
  numbers and places in files (`name.md:12:`) at the left. A text alone between vertical rules, such as an input in
  a box, has its own direction.
- An input keeps one place after its last letter, so the text stays still
  while the cursor moves through it. The cursor after the text goes where the
  next letter will.
- `RowShape` sets a part with Arabic as running text: whole words shaped with
  Core Text, one letter size, even gaps. Words are never fitted to their cells
  one by one; that made some wide and some narrow. Only a row too full for its
  text is narrowed, and all of it alike. Everything else sits on the grid.
  `settleMarks` moves back the marks SF Arabic puts beside their letter.
- `LineReading` finds what UAX #9 would take apart: an Arabic sentence in an
  English line, paths, dates, quotations. It only joins what is certain; a rule
  that guesses wrong is worse than none.
- Programs that shape Arabic themselves send presentation forms; the session
  turns them back into letters (`Script`).

A bug here gets a test in `Tests/RashidCoreTests` first. The BiDi Inspector
(⌥⌘I) shows what was decided for a line.

## Around the terminal

- A theme is data (`TerminalTheme`); the window's colors come from it in
  `Theme`. A new built-in one needs an MIT, Apache or similar licence, the
  colors its author publishes, an entry in `THIRD_PARTY_NOTICES.md`, and must
  pass `ThemeTests`: tashkeel is the first thing low contrast loses.
- `ActivityTracker` decides what a tab's mark shows and what is worth a
  notification, only from what programs report (`SessionEvent`). Text from a
  program is made plain before it shows outside its pane.
- `TextSearch` finds text, folded by `Folding`: use that for any other search
  too. `Links` finds addresses and paths; `LinkTarget` opens them, and must
  never let text in a terminal start a program.
- Rows are counted from the first the session ever had, so a row keeps its number
  while the history moves. Never keep the library's own row numbers.
- What the user types goes through `send` in `TerminalView+Together`, never
  straight to the session: a tab can type in all its panes, and a password must
  not reach one that shows it.
- A new setting is declared in `Settings` with its usual value, and goes into
  `keys` and `load()` there and into `SettingsPage.settings` for the search. It
  must work from the text file while Rashid runs.
- A `rashid://` link can name a folder and nothing else (`FolderLink`), and
  always asks.
- VoiceOver reads `ScreenText`. What is new on screen needs a label there or in
  its view.
- Use `NSPasteboard.current`, so that a script leaves the user's clipboard
  alone.

## Building and running

`make help` lists the targets. SwiftUI's macros need Xcode, not the Command
Line Tools; the Makefile and the scripts set `DEVELOPER_DIR` themselves.

**Run it with `scripts/run.sh`** when developing. A development build keeps
its settings in `build/data`:
`defaults read "$PWD/build/data/dev.nuclis.rashid"`. Deleting `build/` forgets
them. Only `scripts/bundle.sh --release` makes a bundle that uses the Mac's
own places; `scripts/dmg.sh` refuses anything else. `make install` replaces
the user's own Rashid: only when they ask.

## Performance

`make perf` times what a person feels: reading big logs, JSON and a full-screen
program, a screen of Arabic, finding a word in 100,000 lines and memory
(`Sources/RashidBench`, never in the app), then starting, typing and streaming in
the app's own window (`FrameClock`, only in a scripted development build). After
a change to the session, the Arabic layer or the drawing, compare with the commit
before it: `make perf ARGS="--against HEAD~1"`. The window opens over the
others for about 20 seconds in each round, without taking the keyboard;
`--no-window` leaves it out. It is not in `make check`: numbers from another Mac
or another day say nothing. The files it reads are made by it and stay in
`build/perf`. New numbers go into the README and `docs/ARCHITECTURE.md` together.

An improvement counts when it shows in runs with and without it, with the same
steps; one good run is not enough.

## Testing it yourself

A development build can be driven from a file, without the keyboard and
without taking the focus from the user:

```bash
build/Rashid.app/Contents/MacOS/Rashid --script steps.txt
```

```
window
type echo مرحبا
key enter
action splitRight
wait 0.5
screen
pause split
quit
```

`window` prints the number for `screencapture -x -o -l<number> file.png`; take
the picture at a `pause`. All the steps are listed in `Development.swift`; `--contrast`
acts as if the Mac asked for more contrast. With a locked screen use `draw`: it
writes a window into a PNG, without its glass. A
script starts with one new window; `--restore` opens and saves them as usual. The
script runs the user's real shell: use a scratch folder.

The README's demo is such a script (`Support/demo`): `make demo` records it
again after a change that shows in it. Look at the GIF before you commit it.

A script can't check what needs the window in front: real clicks on buttons,
the Arabic keyboard, dead keys. Ask the user for those.
