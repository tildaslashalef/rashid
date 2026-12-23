# How Rashid is built

This is the reference for the code. What it must do is in [SPEC.md](SPEC.md), how
it should look in [DESIGN.md](DESIGN.md).

## Parts

```
Rashid          the app: windows, tabs, panes, settings (AppKit, SwiftUI)
  RashidCore    the session and the Arabic layer, no views
    GhosttyVt   libghostty-vt: parsing, grid, history, keyboard encoding
    CSheenBidi  UAX #9
    CPty        fork and exec
  RashidBrand   the mark
RashidRender    draws the icon files
RashidBench     measures performance; never in the app
```

It is a Swift package without an Xcode project. Swift 6 language mode with strict
concurrency. `Rashid` runs on the main actor by default; `RashidCore` does not.

## From a program to the screen

```
program → Pty → TerminalSession (libghostty-vt) → Screen
        → LineOrder → RowShape → RowPainter → TerminalView
```

1. **Pty** runs the shell and reads its output on a thread of its own.
2. **TerminalSession** gives the output to libghostty-vt. The library's handles
   are not thread-safe, so every use of them holds one lock.
3. **Screen** is a copy of the rows in view and a few above, so that nothing
   holds the lock while drawing.
4. **LineOrder** finds where each cell of a line goes. `LineReading` finds the
   stretches that belong together before UAX #9 runs.
5. **RowShape** makes glyphs with Core Text, and knows the left and right edge of
   every column. The cursor, the mouse, the selection and VoiceOver all ask it.
6. **RowPainter** draws a row. Only rows that changed are drawn again.

What goes the other way, such as a click, an arrow key or a selection, is turned
back into cells before the session sees it. The session and the program only know
the order of the text.

## Where things are

| What | Where |
| --- | --- |
| Order, shaping, box drawing, cursor motion | `RashidCore/Arabic` |
| PTY, input, history, commands, pictures, clipboard | `RashidCore/Session` |
| Search and folding | `Search.swift` |
| Reading view: text to paragraphs, lists, tables | `Page.swift` |
| Text for VoiceOver | `ScreenText.swift`, `TerminalView+Accessibility.swift` |
| Themes and importing them | `RashidCore/Themes` |
| All actions, with titles and shortcuts | `Actions.swift` |
| Windows, tabs, panes | `Rashid/Workspace` |
| Settings, and where they are kept | `Settings.swift`, `RashidCore/SettingsStore.swift` |
| Driving the app from a file | `Development.swift` |

## Decisions

- **libghostty-vt, pinned and unpatched.** `Support/vt.env` names the commit. A
  gap in it is worked around outside, or waits for upstream.
- **Core Text, not Metal.** Drawing a screen takes about 1 ms, and Core Text joins
  Arabic as the Mac does.
- **Running text instead of cells for Arabic.** Fitting each word to its cells
  made some wide and some narrow.
- **One lock and a copied screen,** instead of finer locks. Measured to be enough.
- **Rows are counted from the first the session ever had,** not from the first the
  library still keeps. Find, links and marks stay on their text while old rows go.
- **Our own search and mouse selection.** The library's work on bytes and grid
  cells; ours fold Arabic and follow the screen.
- **History is packed when a pane is quiet,** a step at a time, so that nothing
  waits for the lock.
- **Clipboard questions are answered with nothing at once,** because the terminal
  stands still until they are.
- **Settings have their usual values in one place,** the declarations in
  `Settings`. The store holds only what was changed, and reads the text file again
  before it writes, so that nobody's edit is lost.
- **No dependency without a reason.** SheenBidi is in the repository,
  libghostty-vt is built from source, and there is nothing else.

## Performance

`make perf` measures what a person feels, on files it makes itself. It says
nothing across machines, so a change is compared with the commit before it:
`make perf ARGS="--against HEAD~1"`. For orientation, on the Mac Rashid is made
on, in December 2026:

| | |
| --- | --- |
| Reading a log | about 250 MB/s |
| One frame of Arabic | 2.5 ms |
| One frame of a log | 1.8 ms |
| 100,000 lines in memory | 102 MB, 10 MB once packed |
| Finding a word in them | 0.3 s |
| Slowest frame while a big log streams | 9 ms |

A frame should stay well under 8 ms, the time a 120 Hz screen gives; only the
slowest one in a flood of output takes longer. Slower by more than a few percent
needs a reason in the commit.

## Tests

- `make check` builds and runs the tests of `RashidCore`. A mistake in the Arabic
  layer gets a test before its fix.
- What shows is looked at: a development build runs a script
  (`--script steps.txt`) without taking the keyboard, and stops for pictures or
  draws its windows into files.
- Only a person can check real clicks, the Arabic keyboard, dead keys, and the
  system-wide shortcut.

## Releases

`VERSION` holds the version, `CHANGELOG.md` what is new; What's New shows that
file in the app. `make dmg` builds the disk image. A development build keeps its
settings in `build/data` and can run beside an installed Rashid.
