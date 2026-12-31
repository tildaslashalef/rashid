# How Rashid looks and feels

This is the reference for the interface. What the app does is in
[SPEC.md](SPEC.md).

## Principles

1. **The text is the interface.** Everything around it is quieter than it.
2. **One place for each thing.** An action has one name, one shortcut and one
   icon wherever it appears.
3. **Shape before color.** Whatever a color says, a shape or a word says too.
4. **Nothing moves by itself** except what is working right now.
5. **Plain words.** Short English sentences, no jargon and no jokes. An error
   says what happened and what to do.

## The window

One bar at the top holds the window buttons, the tabs and a few icon buttons. The
panes are below it. There is no sidebar.

| | Comfortable | Compact |
| --- | --- | --- |
| Between panes | 6 | 2 |
| Around them | 6 | 4 |
| Corner radius | 14 | 11 |
| Pane header | 36 | 28 |

The window is glass tinted with the theme, panes are more solid than it, and
panels that float (find, commands, questions) are glass with a bright hairline.
Settings has one slider from tinted to clear. With Reduce Transparency everything
is solid.

A pane's header shows the program, its folder, the text direction and what is
special about it now: a password prompt, typing in all panes. Panes not in use
are a little fainter.

## Color

All colors of the window are made from the terminal theme, in OKLCH, so that both
belong together in any theme.

- **ink**: the theme's foreground, for text.
- **soft**: ink moved a quarter of the way to the background, for what matters
  less.
- **accent**: one of the theme's sixteen colors, for what is chosen or active.
- **red, green, yellow**: failed, finished, needs you.

Each is at least 4.5 to 1 against what is behind it, and 7 to 1 with Increase
Contrast. A strong background color is held back around the window.

A built-in theme needs a free license, the colors its author publishes, body text
of at least 7 to 1 and main colors of at least 3 to 1. Dots and tashkeel are the
first thing low contrast loses.

## Type

- The interface uses the system font: 13 for text, 12 for labels, 11 for notes.
- The terminal uses the system's monospaced font unless another is chosen, at 13
  with a line height of 1.6, which leaves room for tashkeel.
- IBM Plex Mono and IBM Plex Sans Arabic come with Rashid, as a pair made to go
  together.
- Arabic is set 1.22 times as large as Latin, so that both look the same size.

## Controls

- An icon button is 26 wide with a line icon on a 16 grid. It has a tooltip with
  its name and shortcut, and the same name for VoiceOver.
- Icons are drawn for Rashid. System symbols are used for states only.
- The command panel (⇧⌘P) lists every action. An action that needs more, such as
  a theme or a tab, asks in the panel.
- Questions appear in the pane they are about and never stop the terminal.
  Dialogs are for what can't be undone, or what comes from outside. Their usual
  button is the safe one.

## Marks

| State | Mark |
| --- | --- |
| Working | a ring that turns, or fills with the percentage |
| Needs you | exclamation mark, yellow |
| Failed | cross, red |
| Done | check mark, green |

With Reduce Motion the ring stands still.

## The mark of the app

The letter ر, the first of رشيد, with a text cursor where the next letter goes, on
a broken slab after the stone found at Rashid. It is drawn in code
(`Sources/RashidBrand/Mark.swift`); `make brand` writes the files.

## Writing for the interface

- Titles in title case, sentences in sentence case.
- Name things by what the user sees: "What was on screen", not "session state".
- Say "Rashid", not "the app".
