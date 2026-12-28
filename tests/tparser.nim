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

suite "key, time and clef":
  test "a key has a tonic and a mode":
    check parsed("{ \\key d \\minor c4 \\key bes \\major }") ==
      "{ \\key d \\minor c4 \\key bes \\major }"

  test "a key needs a known mode":
    checkFails("{ \\key d c4 }", 1, 10, "mode")
    checkFails("{ \\key d \\foo }", 1, 10, "mode")

  test "a time signature keeps its numbers":
    check parsed("{ \\time 4/4 c1 \\time 6/8 }") == "{ \\time 4/4 c1 \\time 6/8 }"

  test "an incomplete time signature is an error":
    checkFails("{ \\time 4 c1 }", 1, 11, "unexpected word")
    checkFails("{ \\time 4/0 c1 }", 1, 11, "zero")

  test "a clef's name may be quoted":
    check parsed("{ \\clef treble \\clef \"bass_8\" }") == "{ \\clef \"treble\" \\clef \"bass_8\" }"

suite "relative":
  test "octaves stay as written":
    check parsed("\\relative c'' { c4 g' }") == "\\relative c'' { c4 g'4 }"

  test "the reference pitch may be missing":
    check parsed("\\relative { c''4 }") == "\\relative { c''4 }"

  test "relative blocks can be nested":
    check parsed("\\relative c' { c4 \\relative { d } }") == "\\relative c' { c4 \\relative { d4 } }"

  test "relative needs music":
    checkFails("{ \\relative c' }", 1, 16, "expected music after \\relative")

suite "languages":
  test "English note names":
    check parsed("\\language \"english\" { cs4 bf c-sharp fss bff dx e-flat ef es a-natural }") ==
      "{ cis4 bes4 cis4 fisis4 beses4 disis4 ees4 ees4 eis4 a4 }"

  test "in German, b is flat and h is not":
    check parsed("\\language \"deutsch\" { b4 h heses his es as asas }") ==
      "{ bes4 b4 beses4 bis4 ees4 aes4 aeses4 }"

  test "a name from another language is an error":
    checkFails("{ cs4 }", 1, 3, "unknown note name \"cs\"")
    checkFails("\\language \"english\" { cis4 }", 1, 23, "unknown note name \"cis\"")

  test "the older way of including a language file works too":
    check parsed("\\include \"english.ly\" { bf4 }") == "{ bes4 }"

  test "the language can change on the way":
    check parsed("\\language \"deutsch\" { h4 } \\language \"nederlands\" { b }") == "{ b4 } { b4 }"

  test "a language that is not supported is an error":
    checkFails("\\language \"italiano\" { do4 }", 1, 11, "italiano")
    checkFails("\\include \"italiano.ly\" { do4 }", 1, 10, "italiano")

  test "the version is accepted":
    check parsed("\\version \"2.24.0\" { c4 }") == "{ c4 }"

suite "variables":
  test "a variable stands for its music":
    check parsed("mel = { c4 } { \\mel d }") == "{ { c4 } d4 }"

  test "defining a variable is not a piece of its own":
    check parsed("mel = { c4 }") == ""

  test "a variable can use another one":
    check parsed("a-one = { c4 } two = { \\a-one d } \\two") == "{ { c4 } d4 }"

  test "the last definition counts":
    check parsed("mel = { c4 } mel = { d } \\mel") == "{ d4 }"
    check parsed("mel = { c4 } \\mel mel = { d }") == "{ c4 }"

  test "a variable may hold a relative block or be put into one":
    check parsed("mel = \\relative c' { c4 } \\mel") == "\\relative c' { c4 }"
    check parsed("mel = { c4 } \\relative c' \\mel") == "\\relative c' { c4 }"

  test "durations carry over in the order of the text":
    check parsed("mel = { c8 d } { e \\mel f }") == "{ e8 { c8 d8 } f8 }"
    check parsed("mel = { c8 d } { e4 \\mel f }") == "{ e4 { c8 d8 } f4 }"

  test "a quoted name works like a plain one":
    check parsed("\"mel\" = { c4 } \\mel") == "{ c4 }"

  test "values that are not music are passed over":
    check parsed("name = \"x\" { c4 }") == "{ c4 }"
    check parsed("size = 3 { c4 }") == "{ c4 }"
    check parsed("width = -1.5\\cm { c4 }") == "{ c4 }"
    check parsed("meter = 3/4 { c4 }") == "{ c4 }"
    check parsed("big = ##t { c4 }") == "{ c4 }"

  test "a name without a value is an error":
    checkFails("mel { c4 }", 1, 5, "expected = after mel")
    checkFails("mel = ", 1, 7, "expected music")

suite "score and contexts":
  test "a score block is looked through":
    check parsed("\\score { { c4 } }") == "{ { c4 } }"

  test "a context is looked through":
    check parsed("\\new Staff { c4 }") == "{ c4 }"
    check parsed("\\new Voice = \"solo\" \\relative c' { c4 }") == "\\relative c' { c4 }"
    check parsed("\\context Staff = up { c4 }") == "{ c4 }"

  test "contexts can be nested":
    check parsed("\\new Staff \\new Voice { c4 }") == "{ c4 }"

  test "a context needs a type and music":
    checkFails("\\new { c4 }", 1, 6, "unexpected {")
    checkFails("{ \\new Staff }", 1, 14, "expected music after \\new")
