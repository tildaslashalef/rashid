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

1. **Pty** runs the shell and reads its output on a thread of its own. The
   terminal is set up, and that thread reads, before the shell exists. Else macOS
   now and then throws away what a program printed that ends at once. A shell that
   can't start says why through a pipe. macOS takes about 1000 typed bytes at a
   time: a longer text goes in parts, cut only between letters, because fish drops
   a letter whose bytes come apart.
2. **TerminalSession** gives the output to libghostty-vt. The library's handles
   are not thread-safe, so every use of them holds one lock.
3. **Screen** is a copy of the rows in view and a few above, so that nothing
   holds the lock while drawing.
4. **LineOrder** finds where each cell of a line goes. `LineReading` finds the
   stretches that belong together before UAX #9 runs.
5. **RowShape** makes glyphs with Core Text, and knows the left and right edge of
   every column. The cursor, the mouse, the selection and VoiceOver all ask it.
6. **RowPainter** draws a row. Only rows that changed are drawn again.

A pane out of sight, in another tab or under a zoomed one, stops after step 2. Its
title, folder and activity are still read, a few times a second.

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
| What zsh reads first, to mark its commands | `Support/shell/zsh/.zshenv` |
| The fonts that come with Rashid | `Support/fonts`, `FontLibrary.swift` |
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
- **zsh is started with `ZDOTDIR` in the bundle,** and gets its own back in the
  first line it reads. It is the only way to add hooks without changing the
  user's files. Everything else a shell needs is in the protocol.
- **A window whose last tab was closed is kept out of sight** while Undo Close can
  bring it back, instead of keeping its panes somewhere else.
- **No dependency without a reason.** SheenBidi is in the repository,
  libghostty-vt is built from source, and there is nothing else.

## Performance

`make perf` measures what a person feels, on files it makes itself: logs, JSON, a
full-screen program and Arabic text, the same bytes every time. It has two parts:

- `RashidBench` uses `RashidCore` without a window: reading, each step of a frame,
  finding, memory. Its numbers are steady, so it is the one to compare versions
  with.
- The app goes through a script in its real window, with `FrameClock` watching:
  starting, the delay from a key to its letter, and the frames while output pours
  in. A time ends when Core Animation has handed the picture to the window server;
  the screen's own refresh can't be seen from there. A program that only echoes
  takes the typing, so that no shell is measured.

Both warm up first. Loading fonts, and Core Animation's change to the GPU after
some 50 pictures (35 ms), happen once and aren't what a frame costs. The report
gives the middle run and, for frames and letters, the slowest few percent.

It says nothing across machines, so a change is compared with the commit before it:
`make perf ARGS="--against HEAD~1"`. For orientation, on the Mac Rashid is made
on (Apple M4 Pro, macOS 27.3), in December 2026:

| | Middle | Slowest |
| --- | --- | --- |
| A key to its letter, in English | 2.9 ms | 4.9 ms (5%) |
| A key to its letter, in Arabic | 4.3 ms | 10 ms (5%) |
| A frame while a log streams, in the window | 2.1 ms | 20 ms (1%) |
| A frame of a full-screen program, in the window | 2.5 ms | 5.6 ms (1%) |
| One whole frame of Arabic, without a window | 2.5 ms | |
| One whole frame of a log, without a window | 1.8 ms | |
| Reading a log, in the window | 251 MB/s | |
| Reading a full-screen program, in the window | 154 MB/s | |
| Starting, to the prompt | 0.18 s | 0.43 s, the first time after a build |
| 100,000 lines in memory | 102 MB, 10 MB once packed | |
| Finding a word in them | 0.32 s | |

A frame should stay under 8 ms, the time a 120 Hz screen gives. The slowest few
while a log streams don't yet. Slower by more than a few percent needs a reason in
the commit.

## Tests

- `make check` builds and runs the tests. A mistake in the Arabic layer gets a
  test before its fix.
- `RashidCoreTests` runs real programs in real terminals, also the Mac's zsh and,
  where it is installed, fish, each in a home folder of its own.
- `RashidTests` opens tabs, panes and views without a window on the screen, and
  sends them keys and clicks. Outside a bundle Rashid keeps its settings in a
  temporary folder, so the tests never touch the user's.
- What shows is looked at: a development build runs a script
  (`--script steps.txt`) without taking the keyboard, and stops for pictures or
  draws its windows into files.
- Only a person can check real clicks, the Arabic keyboard, dead keys, and the
  system-wide shortcut.

## Releases

`VERSION` holds the version, `CHANGELOG.md` what is new; What's New shows that
file in the app. `make dmg` builds the disk image. A development build keeps its
settings in `build/data` and can run beside an installed Rashid.
