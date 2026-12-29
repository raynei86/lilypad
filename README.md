# lilypad

A command-line tool to turn LilyPond files into MusicXML.

So far it converts scores with a single voice: notes, chords, rests, ties, keys, time signatures,
clefs, pickups and repeats. `\repeat volta` becomes repeat signs with endings. `\repeat unfold` and
all repeats inside of `\unfoldRepeats` are written out. It leaves out everything else, such as
slurs, dynamics, lyrics and titles, and prints a warning for most of it.

It stops at simultaneous music (`<< >>`) and at commands that would change the notes, such as
`\transpose`, `\tuplet`, `\repeat percent` and `\grace`. It also stops if a score includes another
file or uses its own Scheme functions, because there may be notes in them. None of that is supported
yet.

## Usage

```sh
lilypad score.ly
```

This writes `score.musicxml` to the current directory. If there are more scores in the file, they go
to `score-1.musicxml`, `score-2.musicxml` and so on. Files that already exist are replaced.

## Installation

You need [Nim](https://nim-lang.org/install.html) 2.2.16 or later.

```sh
nimble install https://github.com/raynei86/lilypad
```

This puts `lilypad` in `~/.nimble/bin`. If your shell can't find it, add that directory to your
`PATH`.

To build from source instead:

```sh
git clone https://github.com/raynei86/lilypad
cd lilypad
nimble build
```

This leaves the binary in the project directory, so run it as `./lilypad`.

To check that it works, run `lilypad --help`.

## AI statement
This project is heavily AI assisted.

## License

GPL-3.0-only, with two exceptions:

- The scores in `tests/scores` are in the public domain.
- The MusicXML schema in `docs` is published by the W3C Music Notation Community Group under the
  [Final Specification Agreement](https://www.w3.org/community/about/agreements/final/).
