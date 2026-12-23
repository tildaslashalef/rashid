# Rashid

A native macOS terminal with native Arabic text, for developers who work in
English and also write and read Arabic. The interface is English; what runs
inside it can be in either language, or both on one line.

- Arabic is joined, ordered and placed as it should be, at any prompt and in
  any program: typed, pasted, edited, selected and copied. Rashid knows
  nothing about which program is running.
- All the diacritics (tashkeel) are drawn on their letters, and stay in the
  text when it is copied.
- Tables, prompts, line numbers and file names keep their places around it.
- The left and right arrow keys move the cursor the way they point.
- Tabs, split panes, a command panel (⇧⌘P), and a shortcut you can change for
  every action.

The terminal itself is [libghostty-vt](https://github.com/ghostty-org/ghostty);
the text order is the Unicode Bidirectional Algorithm, by
[SheenBidi](https://github.com/Tehreer/SheenBidi).

## Building

Needs a Mac with Apple silicon, macOS 26, Xcode 26 or later, and
[Zig](https://ziglang.org/download) 0.17 for the terminal library, which the
first build downloads at the commit `Support/vt.env` pins and compiles.

```bash
make check      # build and test
make run        # a development build, run
make release    # build/Rashid.app, to install
make dmg        # build/Rashid-<version>.dmg
make install    # a release build into /Applications, opened
```

The `Makefile` wraps the scripts in `scripts/`. A development build keeps its
settings in `build/data`, never in `~/Library`, and can run beside an
installed Rashid.

`bundle.sh` signs with the keychain's "Apple Development" certificate (Xcode
makes one for a free Apple ID) when it has one, so the permissions given to
Rashid survive rebuilds, and ad hoc otherwise. The version is in `VERSION`.

Prompts with icons need a [Nerd Font](https://www.nerdfonts.com) installed;
Rashid finds it by itself.
