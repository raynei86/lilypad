## Runs the lexer and the parser over real scores. See scores/README.md for where they come from.

import std/[os, sequtils, strutils]
import unittest2
import lilypad/[lexer, music, parser]

const Scores = currentSourcePath.parentDir / "scores"

proc count(tokens: seq[Token], kind: TokenKind): int =
  tokens.countIt(it.kind == kind)

proc countNotes(items: seq[Music]): int =
  ## Counts notes and rests.
  for item in items:
    case item.kind
    of mkNote, mkRest: inc result
    of mkSequence: result += countNotes(item.items)
    of mkRelative: result += countNotes(item.body)
    else: discard

proc parseVariable(score, name, before: string): seq[Music] =
  ## Parses a single variable, using only the part of the score above the line `before`.
  let source = readFile(Scores / score & ".ly")
  parse(source[0..source.find("\n" & before)] & "\\" & name).music

suite "lexing real scores":
  for name in ["anna-magdalena-04", "wtk1-prelude1", "wtk1-fugue1", "Chop-28-20", "gymnopedie_1",
      "PineappleRag", "division-violin-02", "Old100-orig", "GoodKingWenceslas"]:
    test name:
      let tokens = tokenize(readFile(Scores / name & ".ly"))
      # A misread string, comment or Scheme expression would swallow some of these.
      check tokens.count(tkOpenBrace) > 0
      check tokens.count(tkOpenBrace) == tokens.count(tkCloseBrace)
      check tokens.count(tkOpenDoubleAngle) == tokens.count(tkCloseDoubleAngle)

  test "FairestIsle stops at a semicolon in its lyrics":
    # Lyrics are not supported yet. Once they are, move this score to the list above.
    try:
      discard tokenize(readFile(Scores / "FairestIsle.ly"))
      fail()
    except SourceError as e:
      check (e.line, e.col) == (68, 24)

suite "parsing one voice from a real score":
  # The numbers are the same as in the output of LilyPond's \displayLilyMusic.
  test "the violin of Duke of Norfolk, with English note names":
    check parseVariable("division-violin-02", "violin", "\\book").countNotes == 615

  test "the soprano of Old 100th":
    check parseVariable("Old100-orig", "sop", "upper=").countNotes == 32

  test "the soprano of Fairest Isle, with German note names":
    check parseVariable("FairestIsle", "sopranoMelody", "text =").countNotes == 94

suite "parsing whole scores":
  # None of them has only one voice. Once chords and simultaneous music are supported, these should
  # parse to the end.
  for (name, line, message) in [("anna-magdalena-04", 69, "simultaneous music"),
      ("Chop-28-20", 68, "chords"), ("division-violin-02", 128, "simultaneous music"),
      ("GoodKingWenceslas", 22, "simultaneous music"), ("gymnopedie_1", 91, "chords"),
      ("Old100-orig", 133, "simultaneous music"), ("PineappleRag", 36, "chords"),
      ("wtk1-fugue1", 101, "chords"), ("wtk1-prelude1", 95, "chords")]:
    test name & " stops at the first " & message:
      try:
        discard parse(readFile(Scores / name & ".ly"))
        fail()
      except SourceError as e:
        check e.line == line
        check message in e.msg
