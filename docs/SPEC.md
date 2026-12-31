# What Rashid does

This is the reference for how Rashid behaves. How it looks is in
[DESIGN.md](DESIGN.md), how it is built in [ARCHITECTURE.md](ARCHITECTURE.md).
A change in behavior changes this file in the same commit.

## What it is for

Rashid is a macOS terminal for developers who work in English and also write
and read Arabic. In most terminals Arabic comes out as separate letters in the
wrong order. In Rashid it reads as it does on a page, in every program, while
everything else a developer needs from a terminal stays as it should be.

Four promises come before any feature:

1. **The grid never changes.** Programs see exactly the cells they wrote. Only
   the drawing is different.
2. **Copied text is the original text,** in reading order, with its diacritics.
3. **Nothing depends on which program runs.** Rashid goes by what the terminal
   protocol says, never by a program's name. The one exception is zsh, which
   needs help to mark its commands; see [Commands](#commands).
4. **Text in a terminal can't act.** It never starts a program, reads the
   clipboard or opens a file without the user.

The interface is in English and runs left to right. The content is any mix.

## Arabic text

### Order

A line is ordered with the Unicode Bidirectional Algorithm (UAX #9), after
these steps:

- **Wrapped rows are one line.** The order is found for the whole line, then
  shown row by row.
- **Columns stay apart.** Box rules, ` | ` and two or more spaces divide a line
  into parts, and each part is ordered on its own.
- **The prompt is not part of the input.** Shells that mark their prompt
  (OSC 133) say where it ends; for the others the session marks the input.
- **Markers and line numbers stay at the left:** `❯`, `-`, `●`, and numbers that
  are set in from the edge or have another color than the text. So does a place
  in a file, as `grep -n` and compilers print it: `ملف.md:12:`.
- **The box of a task** (`- [ ]`, `- [x]`) belongs to the marker. The line goes by
  the text after it, finished or not.
- **Text alone in a box** has a direction of its own.

UAX #9 knows letters, not words, so these are kept in one piece as well:

| What | Example | Rule |
| --- | --- | --- |
| An Arabic sentence in an English line | `a91fe02 fix: أصلح حساب الخصم في cart.ts` | At least two Arabic words side by side and no more Latin words than Arabic ones. Only in output, not while typing |
| A path or address with Arabic parts | `مستندات/ملف-أول.txt` | Its parts run left to right |
| Dates, times, options, ranges | `2026-12-23`, `--force` | Left to right, as one |
| Latin joined to Arabic | `الـC++` | The Latin name keeps its signs |
| Code with brackets, and links | `foo(bar, baz)`, `[a guide](https://…)` | Brackets right after a Latin name are part of it, with the spaces in them |
| Quotations and brackets | `"مرحبا بالجميع"` | Ordered inside, then placed as one |

The rules only join what is certain. A line with a structure of its own, such as
JSON or a log with fields, keeps it.

### Direction

| Setting | Effect |
| --- | --- |
| Automatic (usual) | Each line from its first letter. A line of Arabic output starts at the right edge, or at the left if chosen in Settings |
| Right to left | Lines with right-to-left text start at the right edge |
| Left to right | Every line starts at the left |

A pane can have its own direction (⌥⌘R). Prompts, tables, boxes and text beside
a picture stay where they are.

### Drawing

- Arabic is set as **running text**: whole words, one letter size, even gaps.
  Words are not fitted to their cells one by one. Only a row too full for its
  text is narrowed, and all of it alike.
- Everything else sits on the grid. Latin inside an Arabic part keeps the width
  of a cell but can be a few cells left of its column.
- All diacritics are drawn on their letters.
- Digits of Arabic and Persian come from the font of the letters.
- Programs that shape Arabic themselves send presentation forms. Rashid turns
  them back into letters.
- Ligatures for code (`=>`, `!=`) are optional and never appear inside
  right-to-left words.

Arabic, Persian, Urdu and Hebrew are tested. Zero-width joiners and non-joiners
are kept.

### Typing and selecting

- The left and right arrow keys move the cursor the way they point (can be
  turned off).
- An input keeps one empty place after its last letter, so the text stays still
  while the cursor moves through it. The cost is one extra space before an
  Arabic argument at the end of a command.
- Clicks, selections and the cursor follow the letters on the screen.
- ⌥-click moves the cursor to a place in the input. ⌥-drag selects a rectangle
  as it looks on the screen.
- ⇧-click goes on with the selection from where it began, by letters, words or
  lines as it did. A drag held above or below the text scrolls on, faster the
  farther away it is.
- A key that is held repeats. macOS's choice of accented letters doesn't appear.
- **Retype Word on Other Keyboard** (⇧⌘K) turns the last word into what the same
  keys type on the user's other keyboard. It goes by the keys that were pressed.
- Each pane can remember its keyboard (off at first).

### Reading view

⇧⌘O shows the selection, or else the last output, as a page: lines that a
program broke at its width are paragraphs again, broken at words, each in its
own direction. Lists keep their markers and tables their columns. Space goes
on, Escape closes it.

### Finding

Find ignores case, accents, tashkeel, tatweel and joiners, and takes the forms
of alef, yeh, kaf and teh marbuta as the same: `العربية` finds `العَرَبِيَّةُ` and
`العربيه`.

### BiDi Inspector

⌥⌘I shows how a line was ordered: its runs, their levels, their columns in the
grid and their places on the screen.

## The terminal

### Windows, tabs and panes

- Tabs with the program and its folder; panes that split, zoom, balance and move
  to another tab or window with their program running.
- What was closed can be opened again (⇧⌘T) for 30 seconds, with its programs
  still running. That goes for the last tab of a window too: the window is only
  out of sight until then. A window's own close button ends what is in it at
  once, after asking.
- Windows, tabs, splits, folders and directions open again after quitting.
  Programs start anew.
- **What was on screen** can come back too (off at first). See Safety.
- **Quick terminal:** a window that drops down over any app on a system-wide
  shortcut (off at first).
- **Type in All Panes** (⇧⌘I) sends the typing to every pane of a tab. A password
  goes only to panes that hide what is typed too, and other text never to those.
  Over ssh this can't be told from here, and a note says so.
- **The Dock icon's menu** opens a window or a tab, and goes to the tabs with
  something new.
- When the user's shell can't start, `/bin/zsh` does instead, with a line that
  says why.

### Commands

With a shell that marks its commands (OSC 133), a command and its output belong
together: its exit code and time, copying, saving, reading or typing it again,
going from one to the next, and going to the last one that failed. While its
output scrolls, the command stays named at the top of the pane.

fish marks its commands by itself. zsh doesn't, so Rashid starts it with a file
that does (Settings, Terminal; on at first). The user's own files are read as
always and never changed, and a zsh that has marks already is left alone. Both
shells are tested. Others, and any shell over ssh, need marks of their own.

**Clear Screen** (⌘K) asks the shell for an empty screen and keeps what was above
it. **Clear History** (⌥⌘K) removes what is above the screen for good, in that pane.

**Type Last Command Again** (⇧⌘R) puts a command at the prompt and stops there. What
a program prints can pass for a command, so running it stays with the user.

Lines can be marked (⇧⌘M) to come back to. A mark stays on its text.

### Activity

A tab shows **needs you**, **failed**, **working** or **done**, by shape as well as
color. Notifications, a Dock badge and a sound tell of it when the pane isn't
being looked at, and when a command ran longer than a chosen time. All of it
comes only from what programs report: program status (OSC 7501), progress
(OSC 9;4), notifications (OSC 9, 777), the bell, and command marks. A
notification that a program wrote itself shows with its own title.

### Programs

Everything libghostty-vt understands, and of that in particular: true color,
pictures, also animated (kitty graphics), the kitty keyboard protocol with the
release of keys, hyperlinks (OSC 8), pointer shapes (OSC 22), synchronized output
and mouse reporting with all three buttons. Asked for its name, Rashid answers
`rashid`.

### Themes and settings

- Seventeen themes, light and dark; Ghostty and iTerm theme files can be
  imported; a theme editor for one's own. The window takes its tint from the
  theme.
- Every change applies at once, except the number of lines kept above the screen
  and the marks of zsh: those are for panes opened from then on.
- IBM Plex Mono and IBM Plex Sans Arabic come with Rashid and are first in the
  choice of fonts. The usual ones are the system's.
- Settings can live in `~/.config/rashid/settings.json`. When the file exists it
  decides, and what it leaves out is as Rashid comes. It is read again when it
  changes; changes made in Settings are written into it; keys Rashid doesn't
  know or can't use stay; an edit made meanwhile is kept; a file with a mistake in
  it is reported and never written over.
- Every action has a shortcut that can be changed. Shortcuts need ⌘, so that
  programs get every other key. One in the file that can't be used is named in
  Settings, and the action keeps its usual one.

### Opening folders

The `rashid` command and `rashid://open?path=…` links open a folder in a new
tab. A link can name a folder and nothing else, and always asks first.

## Safety

- **Links** open with ⌘ held, after showing where they really lead. `http`,
  `https` and `mailto` open directly; any other scheme asks. Files open only when
  they are inert (text, pictures, PDF, media). Scripts open in a text editor, and
  anything else is only shown in the Finder.
- **Clipboard:** a program that asks what is on it gets nothing and the user is
  asked. A yes counts from the next time that program asks, until it ends or the
  next prompt. A no holds for as long.
- **Passwords:** while a program hides what is typed, no other app can read the
  keys.
- **Text from programs** is made plain before it shows outside its pane: titles,
  notifications, questions.
- **Pictures** come only in what a program prints. A program can't name a file to
  be read for it.
- **Saved screens** are off at first. They are encrypted with a key in the
  keychain, readable only by the user, kept out of backups, and never made while a
  password is typed. They go with their pane, when either setting is turned off,
  and at the first start after 14 days.
- Titles and checksums are never reported back to programs, and programs can't
  resize the window.

## Accessibility

VoiceOver reads the rows in view as a text area, by line, word and letter, with
the cursor, the selection and the place of each letter on the screen. Reduce
Transparency, Reduce Motion and Increase Contrast are respected.

## Known limits

- Text wraps in the middle of a word, as programs expect of a terminal. The
  reading view is the answer for long text.
- Control sequences with which a program declares its own direction are not
  heard; libghostty-vt doesn't pass them on.
- In the right-to-left direction, commands with paths look jumbled, as UAX #9
  says they should. Automatic is the one for work.
- Sessions end when Rashid quits. There is no background server and no remote
  sessions of its own.
- Shells other than fish and zsh have to be set up to mark their commands, and
  so does every shell on another machine; see the README.
