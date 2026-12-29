# lilypad

A command-line tool to turn LilyPond files into MusicXML.

It can't convert anything yet. So far it can read files with a single voice, including chords.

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

To check that it works, print the music in a LilyPond file as lilypad reads it:

```sh
lilypad --tree score.ly
```

## AI statement
This project is heavily AI assisted.

## License

GPL-3.0-only. The scores in `tests/scores` are in the public domain.
