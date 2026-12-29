# Working on lilypad

A Nim command-line tool to turn LilyPond files into MusicXML. The lexer is done. The parser and the
MusicXML output support a single voice, including chords and repeats.

## Commands

```sh
nim check src/lilypad.nim    # look for compile errors in all of src, without building
nimble build                 # build ./lilypad
nimble test                  # run every tests/t*.nim
nim c -r tests/tlexer.nim    # run one test file
nim r tests/compare.nim      # compare the export with LilyPond, over real scores and random music
nimble lint                  # look for unused code, inconsistent names and broken project rules
nimble format                # format all Nim files with nph
./lilypad score.ly           # write score.musicxml to the current directory
./lilypad --tokens score.ly  # see what the lexer makes of a file
./lilypad --tree score.ly    # see what the parser makes of it
```

Run `nim check` after every edit, before the tests. It takes a second or two and reports all errors
instead of stopping at the first.

- It follows imports, but doesn't look at what uses a file. After changing a module, check
  `src/lilypad.nim` and the tests for that module, such as `nim check tests/tparser.nim`.
- It succeeds despite hints and warnings, so read those too. They point out unused imports and
  variables. `--hints:off` hides the unused variables.

Run the comparison after every change to how music is read or exported. It takes about ten seconds.
CI doesn't run it, because it needs LilyPond 2.27.6.

- It makes up other music each time, so it can find a bug that was there before your change. It
  prints the score that went wrong, and a seed to get the same music again with
  `nim r tests/compare.nim 1234`.
- When lilypad learns something new, add it to `randommusic.nim` too.

Run `nimble format` and `nimble lint` before every commit. CI checks both.

- `nimble format` needs [nph 0.7.0](https://github.com/arnetheduck/nph/releases/tag/v0.7.0) on your
  `PATH`. Other versions may format differently.
- If `nimble lint` can't find the `lint` package, run `nimble refresh`. The project's own rules are in
  `linter.nim`.

Code has to work with Nim 2.2.16. CI runs the tests with that version and with 2.4.4. Nimble may use a
newer version than the `nim` on your `PATH`.

## Layout

- `src/lilypad.nim`: command-line arguments and error messages
- `src/lilypad/lexer.nim`: source text to tokens
- `src/lilypad/parser.nim`: tokens to music, with warnings for what it skipped
- `src/lilypad/commands.nim`: the arguments of the commands that the parser skips, and which of them
  change the notes
- `src/lilypad/music.nim`: the types for that music, which the export uses too
- `src/lilypad/notenames.nim`: note names in Dutch, English and German
- `src/lilypad/voice.nim`: music to scores, as flat lists of notes with their real pitches, and with
  repeats written out or marked by signs
- `src/lilypad/musicxml.nim`: a score to MusicXML, divided into bars
- `tests/tlexer.nim`, `tests/tparser.nim`, `tests/tvoice.nim`, `tests/tmusicxml.nim`,
  `tests/tcli.nim`: tests for each part
- `tests/tscores.nim`: runs all of it over the real scores in `tests/scores`
- `tests/compare.nim`: compares the export with LilyPond, using `log.ily` to see what LilyPond does
  and `randommusic.nim` to make up scores
- `docs/musicxml.xsd`: the official MusicXML 4.0 schema, to look up what an element means and in
  which order its children go. Don't edit it.

## Rules

- Keep it simple. Don't add options, abstractions or dependencies before something needs them.
- Write the test first and watch it fail.
- When unsure how LilyPond reads something, try it with `lilypond` instead of guessing.
- Make small commits that each do one thing. Give them a type and a scope, like `feat(parser):` or
  `docs(readme):`, and explain in the message why the change is needed.
- Don't edit the files in `tests/scores`. Only add scores marked `license = "CC0-1.0"`, and list
  them in the README there.

## Good to know

- The lexer doesn't recognise note names, because they depend on `\language`. That is the parser's
  job.
- The parser calls `next()` for one token at a time. Lyrics and markup need their own lexer modes,
  and only the parser knows when to switch. Those modes don't exist yet, so characters such as `;`
  in lyrics raise a `SourceError`.
- The parser keeps octaves as written. Inside `\relative` they depend on where a variable is used,
  so `voice.nim` works them out in a separate pass. The same goes for the pitch of a bare duration,
  such as the second note in `c4 8`.
- If skipping a command makes the notes or barlines wrong, add it to `MusicChanges` in
  `commands.nim`, or to `BarProperties` if it is a property. The export stops at those,
  while `--tree` only warns about them.
- The export counts lengths in 1024th notes. Tuplets will need a number that can be divided by 3, 5
  and so on.
- In the flat list of a score, repeat signs and endings are items of their own. Tests show them as
  `|: c'1 [1 d'1 :| [2 e'1 ]`.
- A repeat sign within a bar splits it into two measures, because MuseScore ignores the end of a
  repeat inside of a measure. The second one is implicit, with a number such as `X1`.
- In LilyPond, all endings of a repeat begin at the same place in the bar, whatever the length of
  the one before.
- An ending without notes has no bracket. In the flat list, `[` without a number stands for one at
  the end, because the music after it goes on where the endings began.
- If the endings begin in the pickup at the start of a score, the pickup counts as a bar in none of
  them. Two bars can then have the same number, as in LilyPond.
- The music has no line numbers, so errors in the export name the score and bar instead.
- A chord is a note with several pitches. An empty one, `<>`, is an item of its own, so that a tie
  after it doesn't end up on the note before. The parser stops at `q` and at ties inside a chord
  such as `<c~ e>`, because skipping them would give wrong music.
- To skip a command, the parser has to know its arguments. If a command takes numbers, words or
  pitches, or needs music after it, add it to `commands.nim`. All others take strings and Scheme at
  most, so anything else after them is read as music or is an error, and no note gets lost.
