## Runs the lexer and the parser over real scores. See scores/README.md for where they come from.

import std/[os, sequtils, strutils]
import unittest2
import lilypad/[lexer, music, musicxml, parser, voice]

const Scores = currentSourcePath.parentDir / "scores"

proc count(tokens: seq[Token], kind: TokenKind): int =
  tokens.countIt(it.kind == kind)

proc countNotes(items: seq[Music]): int =
  ## Counts notes, chords and rests.
  for item in items:
    if item.kind in {mkNote, mkRest}:
      inc result
    elif item.kind in Blocks:
      result += countNotes(item.items)

proc parseVariable(score, name, before: string): seq[Music] =
  ## Parses a single variable, using only the part of the score above the line `before`.
  let source = readFile(Scores / score & ".ly")
  parse(source[0 .. source.find("\n" & before)] & "\\" & name).music

suite "lexing real scores":
  for name in [
    "anna-magdalena-04", "wtk1-prelude1", "wtk1-fugue1", "Chop-28-20", "gymnopedie_1",
    "PineappleRag", "division-violin-02", "Old100-orig", "GoodKingWenceslas",
    "Arban_first", "AveMaria", "BistDuBeiMir", "CavalliniNo3", "bwv1013", "k560b",
    "bach_siciliano_bmv_1031",
  ]:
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

# LilyPond's \displayLilyMusic shows the same numbers of notes and rests as the tests below.

suite "parsing whole scores with one voice":
  for (name, notes) in [
    ("Arban_first", 4960),
    ("AveMaria", 140),
    ("BistDuBeiMir", 182),
    ("CavalliniNo3", 378),
    ("bwv1013", 2125),
    ("k560b", 312),
  ]:
    test name:
      check parse(readFile(Scores / name & ".ly")).music.countNotes == notes

suite "parsing one voice from a real score":
  test "the violin of Duke of Norfolk, with English note names":
    check parseVariable("division-violin-02", "violin", "\\book").countNotes == 615

  test "the soprano of Old 100th":
    check parseVariable("Old100-orig", "sop", "upper=").countNotes == 32

  test "the soprano of Fairest Isle, with German note names":
    check parseVariable("FairestIsle", "sopranoMelody", "text =").countNotes == 94

  test "the upper voices of Gymnopédie No. 1, with chords":
    check parseVariable("gymnopedie_1", "top", "middle =").countNotes == 85
    check parseVariable("gymnopedie_1", "middle", "bottom =").countNotes == 92

  test "the right hand of Bach's prelude, which ends in a chord":
    check parseVariable("wtk1-prelude1", "right", "left =").countNotes == 479

  test "the soprano of Bach's fugue, which ends in a chord":
    check parseVariable("wtk1-fugue1", "soprane", "alt =").countNotes == 240

suite "converting whole scores with one voice":
  # LilyPond has the same number of bars.
  for (name, bars) in [
    ("AveMaria", @[41]),
    ("BistDuBeiMir", @[45]),
    ("CavalliniNo3", @[79]),
    ("k560b", @[32, 32]),
    ("bwv1013", @[47, 62, 46, 70]),
  ]:
    test name:
      let music = parse(readFile(Scores / name & ".ly")).music
      var found: seq[int]
      for score in scores(music):
        let document = score.toMusicXml
        # A pickup and the second part of a split bar do not count.
        found.add document.count("<measure ") - document.count("implicit=\"yes\"")
      check found == bars

  # Once these commands are supported, move the scores to the list above.
  for (name, command) in [("Arban_first", "transpose")]:
    test name & " needs \\" & command:
      let warnings = parse(readFile(Scores / name & ".ly")).warnings
      check warnings.mapIt(it.unsupported).filterIt(it != "") == @["\\" & command]

suite "parsing whole scores with several voices":
  # Once simultaneous music is supported, these should parse to the end.
  for (name, line) in [
    ("anna-magdalena-04", 69),
    ("Chop-28-20", 68),
    ("division-violin-02", 128),
    ("GoodKingWenceslas", 22),
    ("gymnopedie_1", 218),
    ("Old100-orig", 133),
    ("PineappleRag", 41),
    ("bach_siciliano_bmv_1031", 143),
    ("wtk1-fugue1", 177),
    ("wtk1-prelude1", 102),
  ]:
    test name & " stops at the first simultaneous music":
      try:
        discard parse(readFile(Scores / name & ".ly"))
        fail()
      except SourceError as e:
        check e.line == line
        check "simultaneous music" in e.msg
