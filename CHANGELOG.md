# What's new in Rashid

## 1.0.0

The first stable version.

### Arabic

- Code in an Arabic line keeps its brackets: `foo(bar, baz)` reads as it was written, and so do Markdown links.
- Finished and open tasks (`- [x]`, `- [ ]`) start at the same edge.
- **IBM Plex Mono and IBM Plex Sans Arabic** come with Rashid, a pair made to go together. Choose them in Settings, Terminal.

### Windows and tabs

- **Undo Close** (⇧⌘T) also brings back the last tab of a window, with its programs still running.
- The Dock icon's menu opens windows and tabs, and goes to the tabs with something new.

### Commands

- **zsh works like fish from the start:** each command and its output belong together, with nothing to add to your files. Settings, Terminal turns it off.
- **Clear History** (⌥⌘K) removes what is above the screen for good.
- Clear Screen reaches all panes while you type in all of them.

### Keyboard and mouse

- A key that is held repeats, instead of offering accented letters.
- ⇧-click goes on with a selection, and a drag held past the edge keeps scrolling.
- Programs get the middle button, dragging with the right one, and the release of keys when they ask for it.

### Settings

- A shortcut in the settings file that can't be used is named in Settings, and more ways to write one are understood, such as `command+shift+d`.

### Fixed

- The last output of a program that ends at once is no longer lost now and then.
- A long text in Arabic arrives whole when you paste it. fish now and then lost a letter of it.
- A long command in Arabic is remembered whole, in fish and in zsh.
- When your shell can't start, `/bin/zsh` takes its place and says why, instead of the window closing without a word.
- A tab in the background with a lot of output uses far less of the processor.
- A notification that a program wrote shows with its own title, not as “needs you”.
- Links to files on this Mac open however the program writes the Mac's name.

## 1.0.0-preview.1

The first preview of 1.0: everything planned for it is here, and it stays a
preview until it has been used enough to be called stable.

### Arabic

- **Reading view** (⇧⌘O) opens output as a page: paragraphs whole again, each in its own direction, lists and tables in place.
- **Retype Word on Other Keyboard** (⇧⌘K) turns a word typed on the wrong keyboard into the one you meant.
- Each pane can remember its keyboard: Arabic in one, English in another.
- Persian, Urdu and Hebrew are tested languages, and search knows their letters.
- Results of `grep -n` keep the file and line number at the left, also when the file has an Arabic name.

### Commands

- Each command and its output belong together: right-click it to copy, save or read its output, or to type it again.
- Go to the last failed command (⇧⌘E), and mark lines to come back to (⇧⌘M).
- Select with the keyboard (⇧⌘X), copy with colors (⌥⌘C), and select a rectangle by dragging with ⌥.

### Windows and panes

- **Quick terminal** drops down over any app. Turn it on in Settings, General.
- Type in all panes of a tab at once (⇧⌘I). Passwords stay where they are hidden.
- Move a pane to another tab or window, with its program running.
- What was on screen can come back after quitting, encrypted on this Mac.

### Pictures

- Programs can show pictures, also ones that move (the kitty graphics protocol).

### Your setup

- Settings can live in `~/.config/rashid/settings.json`, for your dotfiles.
- A theme editor, ligatures, and cursor and color settings.
- The `rashid` command and `rashid://` links open folders. A link always asks first.

### Safety

- A program has to ask before it reads the clipboard, and a yes is for that program only.
- No other app can read the keyboard while you type a password.
- VoiceOver reads the terminal by line, word and letter, and Increase Contrast is respected.

## 0.2.0

- Find, links with ⌘, windows that open again, notifications when a program needs you, and seventeen themes.

## 0.1.0

- A terminal with tabs, split panes and a command panel, whose Arabic is joined, ordered and placed as it should be.
