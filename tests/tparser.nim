import std/strutils
import unittest2
import lilypad/[lexer, music, parser]

proc parsed(source: string): string =
  parse(source).music.join(" ")

template checkFails(source: string, atLine, atCol: int, message: string) =
  try:
    discard parse(source)
    checkpoint "no SourceError for: " & source
    fail()
  except SourceError as e:
    check (e.line, e.col) == (atLine, atCol)
    check message in e.msg

suite "notes":
  test "a note has a pitch and a duration":
    check parsed("{ c4 d8 }") == "{ c4 d8 }"

  test "octave marks add up":
    check parsed("{ c''4 d,8 e',4 }") == "{ c''4 d,8 e4 }"

  test "sharps and flats are part of the note name":
    check parsed("{ cis4 bes4 fisis4 geses4 }") == "{ cis4 bes4 fisis4 geses4 }"

  test "es and as are short for ees and aes":
    check parsed("{ es4 as4 eses4 ases4 }") == "{ ees4 aes4 eeses4 aeses4 }"

  test "an unknown note name is an error":
    checkFails("{ c4 x4 }", 1, 6, "unknown note name \"x\"")

suite "durations":
  test "a missing duration repeats the one before":
    check parsed("{ c8. d r e2 f }") == "{ c8. d8. r8. e2 f2 }"

  test "the first duration defaults to a quarter":
    check parsed("{ c d }") == "{ c4 d4 }"

  test "a duration can have several dots":
    check parsed("{ c4.. }") == "{ c4.. }"

  test "a duration can be multiplied":
    check parsed("{ R1*2 c4*2/3 d }") == "{ R1*2 c4*2/3 d4*2/3 }"
    check parsed("{ c4*2*1/3 }") == "{ c4*2/3 }"

  test "a duration has to be a power of two":
    checkFails("{ c3 }", 1, 4, "not a note length")
    checkFails("{ c0 }", 1, 4, "not a note length")

  test "a number that is too large is an error":
    checkFails("{ c99999999999999999999 }", 1, 4, "too large")

  test "multiplying by a fraction over zero is an error":
    checkFails("{ c4*1/0 }", 1, 8, "zero")

suite "rests":
  test "rests, full-measure rests and spacers differ":
    check parsed("{ r4 R1 s2. }") == "{ r4 R1 s2. }"

suite "ties":
  test "a tilde ties the note before it":
    check parsed("{ c4~ c d ~ d }") == "{ c4 ~ c4 d4 ~ d4 }"

  test "a tie needs a note":
    checkFails("{ ~ c4 }", 1, 3, "tie")
    checkFails("{ r4 ~ }", 1, 6, "tie")

suite "structure":
  test "sequences can be nested and empty":
    check parsed("{ c4 { d e } { } }") == "{ c4 { d4 e4 } { } }"

  test "a source can hold several pieces":
    check parsed("{ c4 } { d }") == "{ c4 } { d4 }"

  test "bar checks are left out":
    check parsed("{ c1 | d | }") == "{ c1 d1 }"

  test "an unclosed brace is reported where it opens":
    checkFails("{ c4\n { d", 2, 2, "unclosed {")

  test "a stray token is an error":
    checkFails("{ c4 = }", 1, 6, "unexpected =")
    checkFails("{ c4 } }", 1, 8, "unexpected }")
