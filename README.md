<h3 align="center"><img src="docs/media/icon.png" alt="The Rashid icon: a cursor and the Arabic letter ra on a dark stone" width="140"></h3>

# Rashid (رشيد)

**A macOS terminal whose Arabic is right.**

Developers who write Arabic have had to live with terminals that show it as
separate letters in the wrong order. An answer from an AI agent, a Markdown file,
your own notes: all of it hard to read, and harder to edit. Rashid is a
terminal in which Arabic is joined, ordered and placed as on a page, at any prompt
and in any program. The interface is English; what runs in it is any mix.

It is named after Rashid (رشيد), the town in Egypt that Europe calls Rosetta, where
a stone was found with one text in several scripts, side by side.

![Rashid showing an Arabic note about the Rosetta Stone beside English commands in split panes, fixing a command typed on the Arabic keyboard, searching, and the reading view](docs/media/demo.gif)

*Recorded from the real app with `make demo`.*

## What this is, and isn't

Rashid is an experiment, made for fun in my free time. It doesn't try to compete
with a full terminal such as Ghostty or Rex. It is one process with no multiplexer
built in: quitting Rashid ends what runs in it, where Rex, for example, keeps
sessions going in the background.

**Fork it freely.** The [license](LICENSE) lets you do what you like with it. Issues
and pull requests are closed, because I can't promise the time they deserve.

## Arabic

- Letters join, all diacritics (tashkeel) sit where they should, and words have
  one size with even gaps.
- Mixed lines read right: an Arabic sentence in an English paragraph, a path with
  Arabic folders, numbers, quotations. Tables, prompts and line numbers keep
  their places.
- The cursor, arrow keys, clicks and selections follow what you see. Copied text
  is always the original.
- **Retype Word** (⇧⌘K) for when you forgot which keyboard was on: `لهف` becomes
  `git`, and pressing it again fixes the word before. It goes by the keys you
  pressed, so it works for any command, path or word, in both directions.
- **Reading view** (⇧⌘O) shows long output as a page.
- Find takes Arabic however it is written: `العربية` finds `العَرَبِيَّةُ` and `العربيه`.
- Persian, Urdu and Hebrew are tested too.

## Terminal

- Tabs, split panes, a quick terminal over any app, typing in several panes at
  once, and windows that open again after quitting.
- Commands as blocks: copy, save, read or type one again, and go to the last
  failure.
- Tabs that show when a program needs you, failed, works or is done.
- Pictures, true color, links with ⌘, ligatures, selecting with the keyboard.
- Seventeen themes, a theme editor, and Ghostty and iTerm theme files.
- A command panel (⇧⌘P), a shortcut you can change for every action, and settings
  that can live in your dotfiles.
- Careful with secrets: programs ask before they read the clipboard, and
  passwords can't be read by other apps.

## Status

Version 1.0.0 is in preview: complete, and in use to find what is still wrong.
Rashid needs macOS 26 and a Mac with Apple silicon.

## Building

You need Xcode 26 or later and [Zig](https://ziglang.org/download) 0.17. The
first build downloads the source of libghostty-vt and compiles it.

```bash
make check      # build and test
make run        # a development build, beside an installed Rashid
make dmg        # build/Rashid-<version>.dmg
make install    # a release build into /Applications
```

Prompts with icons need a [Nerd Font](https://www.nerdfonts.com); Rashid finds an
installed one by itself.

## Command marks

Blocks, going from command to command and exit codes need a shell that marks its
commands (OSC 133). fish does by itself. For zsh, add this at the end of
`~/.zshrc`:

```zsh
# Tell the terminal where each command starts and ends (OSC 133).
command-marks-precmd()  { print -Pn '\e]133;D;%?\a\e]133;A\a' }
command-marks-preexec() { print -n '\e]133;C\a' }
precmd_functions=(command-marks-precmd $precmd_functions)
preexec_functions+=(command-marks-preexec)
PS1+=$'%{\e]133;B\a%}'
```

Rashid changes nothing in your shell's own files.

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
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Documents

- [What it does](docs/SPEC.md)
- [How it looks and feels](docs/DESIGN.md)
- [How it is built](docs/ARCHITECTURE.md)
- [What's new](CHANGELOG.md)

## License

Rashid is under the [MIT License](LICENSE).
