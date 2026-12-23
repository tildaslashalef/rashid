# What's new in Rashid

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
