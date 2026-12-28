# Working on lilypad

A Nim command-line tool to turn LilyPond files into MusicXML. The lexer is done. The parser and the
MusicXML output don't exist yet.

## Commands

```sh
nimble build                 # build ./lilypad
nimble test                  # run every tests/t*.nim
nim c -r tests/tlexer.nim    # run one test file
./lilypad --tokens score.ly  # see what the lexer makes of a file
```

Code has to work with Nim 2.2.10. Nimble may use a newer version than the `nim` on your `PATH`.

## Layout

- `src/lilypad.nim`: command-line arguments and error messages
- `src/lilypad/lexer.nim`: source text to tokens
- `tests/tlexer.nim`, `tests/tcli.nim`: tests for the two files above
- `tests/tscores.nim`: runs the lexer over the real scores in `tests/scores`

## Rules

- Keep it simple. Don't add options, abstractions or dependencies before something needs them.
- Write the test first and watch it fail.
- When unsure how LilyPond reads something, try it with `lilypond` instead of guessing.
- Make small commits that each do one thing. Use prefixes like `feat:` and `test:`, and explain in
  the message why the change is needed.
- Don't edit the files in `tests/scores`. Only add scores marked `license = "CC0-1.0"`, and list
  them in the README there.

## Good to know

- The lexer doesn't recognise note names, because they depend on `\language`. That is the parser's
  job.
- The parser should call `next()` for one token at a time. Lyrics and markup need their own lexer
  modes, and only the parser knows when to switch. Those modes don't exist yet, so characters such
  as `;` in lyrics raise a `SourceError`.
