## Runs the lexer over real scores. See scores/README.md for where they come from.

import std/[os, sequtils]
import unittest2
import lilypad/lexer

const Scores = currentSourcePath.parentDir / "scores"

proc count(tokens: seq[Token], kind: TokenKind): int =
  tokens.countIt(it.kind == kind)

suite "real scores":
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
