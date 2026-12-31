<div align="center">

<img src="docs/media/icon.png" alt="The Rashid icon: a cursor and the Arabic letter ra on a dark stone" width="140">

# Rashid (رشيد)

**A macOS terminal whose Arabic is right.**

macOS 26 · Apple silicon · MIT License

[What you get](#what-you-get) · [Install](#install) · [First steps](#first-steps) · [What's new](CHANGELOG.md)

</div>

![Rashid showing an Arabic note about the Rosetta Stone beside English commands in split panes, fixing a command typed on the Arabic keyboard, searching, a task list, the reading view, a closed tab that comes back with its program running, and a light theme with the IBM Plex fonts](docs/media/demo.gif)

*Recorded from the real app with `make demo`.*

## Why

Developers who write Arabic have had to live with terminals that show it as
separate letters in the wrong order. An answer from an AI agent, a Markdown file,
your own notes: all of it hard to read, and harder to edit.

In Rashid, Arabic is joined, ordered and placed as on a page, at any prompt and in
any program. Programs notice nothing: they see the same grid as in every other
terminal, and what you copy is the original text. The interface is English; what
runs in it is any mix.

It is named after Rashid (رشيد), the town in Egypt that Europe calls Rosetta, where
a stone was found with one text in several scripts, side by side.

## What you get

### Arabic as on a page

- **Whole words.** Letters join, all diacritics (tashkeel) sit where they should, and
  words have one size with even gaps.
- **Mixed lines that read right:** an Arabic sentence in an English paragraph, a path
  with Arabic folders, numbers, quotations, code with its brackets. Tables, task
  lists, prompts and line numbers keep their places.
- **Editing that follows what you see:** the cursor, the arrow keys, clicks and
  selections.
- **Retype Word** (⇧⌘K), for when you forgot which keyboard was on: `لهف` becomes `git`,
  and pressing it again fixes the word before. It works for any command, path or
  word, in both directions.
- **Reading view** (⇧⌘O) shows long output as a page, with its lines whole again.
- **Find** takes Arabic however it is written: `العربية` finds `العَرَبِيَّةُ` and `العربيه`.
- **IBM Plex Mono and IBM Plex Sans Arabic,** a pair made to go together, come with it.

Persian, Urdu and Hebrew are tested too.

### Commands, not only lines

- A command and its output belong together: copy, save, read or type one again, and go
  straight to the last one that failed (⇧⌘E).
- A tab shows when a program **needs you**, **failed**, **works** or is **done**.
  Notifications and the Dock icon's menu take you there.
- fish and zsh work fully from the first start. Your own files stay as they are.

### Windows that keep your work

- **Undo Close** (⇧⌘T) brings back a pane or a tab for 30 seconds after you close it, with
  its programs still running. That goes for the last tab of a window too.
- Windows, tabs, splits and folders open again after quitting.
- Split, zoom and balance panes, move one to another tab or window with its program
  running, or type in all of them at once.
- A quick terminal that drops down over any app, on a shortcut that you choose.

### All that you expect of a terminal

- True color, pictures, ligatures, every mouse button, the kitty keyboard protocol, and
  links with ⌘.
- Seventeen themes, a theme editor, and Ghostty and iTerm theme files.
- A command panel (⇧⌘P), and a shortcut you can change for every action.
- VoiceOver reads the screen, by line, word and letter.

### Careful with what is yours

- A program that wants to read the clipboard has to ask you first.
- While you type a password, no other app can read the keys.
- A link shows where it really leads, and never starts a program.

## Install

1. Get the disk image from [Releases](https://github.com/tildaslashalef/rashid/releases).
2. Open it and drag Rashid to Applications.
3. Open Rashid once. It isn't notarized by Apple, so macOS stops it the first time: go to
   System Settings, Privacy & Security, and choose **Open Anyway**.

Rashid needs macOS 26 or later and a Mac with Apple silicon.

## First steps

| | |
| --- | --- |
| ⇧⌘P | Everything Rashid can do, by name |
| ⌘T, ⌘N | A new tab, a new window |
| ⌘D, ⇧⌘D | Split right, split down |
| ⌥⌘ and an arrow | Go to the pane beside |
| ⌘↑, ⌘↓ | Go from command to command |
| ⇧⌘C | Copy the last output |
| ⇧⌘K | Retype the last word on the other keyboard |
| ⇧⌘O | Read the last output, or what is selected, as a page |
| ⌘F | Find |
| ⇧⌘T | Undo Close |
| ⌘, | Settings |

**From any terminal:** turn on the `rashid` command in Settings, General. Then
`rashid ~/Code` opens that folder in a new tab. The command is in `~/.local/bin`, which
has to be in your `PATH`.

**Settings as a file:** everything in Settings can live in
`~/.config/rashid/settings.json`, beside your other dotfiles. Settings, General makes
the file for you. What you leave out stays as Rashid comes, and Rashid reads the file
again whenever it changes:

```json
{
  "appearance.theme": "dark",
  "themes.dark": "tokyo-night",
  "terminal.fontFamily": "IBM Plex Mono",
  "arabic.fontFamily": "IBM Plex Sans Arabic",
  "terminal.fontSize": 14,
  "shortcuts": {
    "splitRight": "shift+cmd+right"
  }
}
```

**Icons in your prompt** need a [Nerd Font](https://www.nerdfonts.com). Rashid finds an
installed one by itself.

### Other shells, and shells over ssh

What Rashid knows of commands comes from marks that the shell prints (OSC 133). fish
prints them by itself, and Rashid takes care of zsh; Settings, Terminal turns that
off.

Another shell, or one on another machine, has to print them itself: `A` before its
prompt, `B` after it, `C` when a command starts and `D` with the exit code when it ends.
For zsh over ssh, add this at the end of `~/.zshrc` there:

```zsh
# Tell the terminal where each command starts and ends (OSC 133).
command-marks-precmd()  { print -Pn '\e]133;D;%?\a\e]133;A\a' }
command-marks-preexec() { print -n '\e]133;C\a' }
precmd_functions=(command-marks-precmd $precmd_functions)
preexec_functions+=(command-marks-preexec)
PS1+=$'%{\e]133;B\a%}'
```

## Performance

On an Apple M4 Pro with macOS 27.3, in December 2026, with the last preview before
1.0.0:

| | |
| --- | --- |
| From a key to its letter, in English | 2.9 ms |
| From a key to its letter, in an Arabic line | 4.3 ms |
| From opening Rashid to a prompt | 0.18 s |
| Reading a log of 200 MB in the window | 251 MB/s |
| Reading what a full-screen program draws | 154 MB/s |
| Drawing a whole new screen of Arabic | 2.5 ms |
| 100,000 lines of history in memory | 102 MB, 10 MB once it is quiet |
| Finding an Arabic word in them | 0.32 s |

`make perf` measures these, on files it makes itself and in the app's real window. They
are the middle of five runs. Times in the window end when macOS has the picture; the
screen shows it at its next refresh. Numbers from another Mac can't be compared with
these, but two versions on the same Mac can: `make perf ARGS="--against HEAD~1"`.

## What this is, and isn't

Rashid started as an experiment, made for fun in my free time. Since version 1.0.0 it is
stable: your settings file, your shortcuts, the `rashid` command and `rashid://` links
keep working through every 1.x.

It doesn't try to compete with a full terminal such as Ghostty or Rex. It is one process
with no multiplexer built in: quitting Rashid ends what runs in it, where Rex, for
example, keeps sessions going in the background. The other limits are in
[what it does](docs/SPEC.md#known-limits).

**Fork it freely.** The [license](LICENSE) lets you do what you like with it. Issues
and pull requests are closed, because I can't promise the time they deserve.

## Building

You need Xcode 26 or later and [Zig](https://ziglang.org/download) 0.17. The
first build downloads the source of libghostty-vt and compiles it.

```bash
make check      # build and test
make run        # a development build, beside an installed Rashid
make dmg        # build/Rashid-<version>.dmg
make install    # a release build into /Applications
```

| | |
| --- | --- |
| [What it does](docs/SPEC.md) | Every behavior, and its limits |
| [How it looks and feels](docs/DESIGN.md) | The interface and its rules |
| [How it is built](docs/ARCHITECTURE.md) | The layers, and why they are so |
| [What's new](CHANGELOG.md) | What changed in each version |

## Credits

**[libghostty](https://github.com/ghostty-org/ghostty)** is the terminal inside
Rashid: the parser, the grid, the history, the keyboard and picture protocols.
Mitchell Hashimoto and the Ghostty contributors made one of the best terminals
there is, and then made its core a library that others can build on. Without it
there would be no Rashid.

**[Rex](https://www.superlogical.com/rex)**, by Superlogical, is the terminal
Rashid was made in, and the one that showed how calm and quick a terminal can
feel. Its tabs, command panel and care for detail were the model for ours, and
its [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status)
is how a tab knows that a program needs you. Rashid uses none of its code or
assets.

The order of Arabic text is worked out by
[SheenBidi](https://github.com/Tehreer/SheenBidi), by Muhammad Tayyab Akram. The
themes are by their own authors. Their licenses are in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). IBM Plex Mono and IBM Plex Sans
Arabic, by IBM, come with Rashid under the SIL Open Font License.

## License

Rashid is under the [MIT License](LICENSE).
