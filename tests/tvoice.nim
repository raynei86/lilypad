import std/[sequtils, strutils]
import unittest2
import lilypad/[music, parser, voice]

proc voices(source: string): seq[string] =
  scores(parse(source).music).mapIt(it.join(" "))

# The pitches here are those that LilyPond 2.27.6 comes up with.

suite "octaves":
  test "outside of a block that says otherwise, they are as written":
    check voices("{ c'4 { g, } c''' }") == @["c'4 g,4 c'''4"]

  test "in \\relative, each note is as close as possible to the one before":
    check voices("\\relative c' { f4 b f ces fis }") == @["f'4 b'4 f'4 ces'4 fis'4"]
    check voices("\\relative c' { c4 g' c, a, }") == @["c'4 g'4 c'4 a,4"]

  test "without a reference pitch, the first note is as written":
    check voices("\\relative { c'4 g }") == @["c'4 g4"]
    check voices("\\relative { b4 }") == @["b4"]

  test "the notes of a chord follow each other, and the next note follows the first":
    check voices("\\relative c' { <c g' c>4 <e a,> c' }") ==
      @["<c' g' c''>4 <e' a>4 c''4"]

  test "a rest with a pitch counts, others do not":
    check voices("\\relative c' { c4 a'\\rest c }") == @["c'4 a'4\\rest c''4"]
    check voices("\\relative c' { c4 r a' }") == @["c'4 r4 a'4"]

  test "\\fixed adds the octave of its reference pitch":
    check voices("\\fixed c'' { c4 g b, }") == @["c''4 g''4 b'4"]
    check voices("\\fixed g' { c4 g b, }") == @["c'4 g'4 b4"]
    check voices("\\absolute { c'4 }") == @["c'4"]

  test "a block inside \\relative does not matter to the notes after it":
    check voices("\\relative c' { c4 \\relative c''' { g4 } e }") == @["c'4 g''4 e'4"]
    check voices("\\relative c' { c4 \\absolute { g''4 } e }") == @["c'4 g''4 e'4"]
    check voices("\\relative c' { c4 \\fixed c'' { g4 } e }") == @["c'4 g''4 e'4"]

  test "in \\relative, a failed octave check corrects the note and those after it":
    check voices("\\relative c' { c4 g'='' c, d }") == @["c'4 g''4 c''4 d''4"]
    check voices("\\relative c' { c4 g'=' c, }") == @["c'4 g'4 c'4"]
    check voices("\\relative c' { <c e g'=''>4 c }") == @["<c' e' g''>4 c'4"]
    check voices("\\relative c' { <c='' e g>4 c }") == @["<c'' e'' g''>4 c''4"]
    check voices("\\relative c' { c4 a'=''\\rest c }") == @["c'4 a''4\\rest c'''4"]

  test "outside of \\relative, an octave check changes nothing":
    check voices("{ g'=''4 c' \\octaveCheck c'' g' }") == @["g'4 c'4 g'4"]
    check voices("\\fixed c' { g=''4 c }") == @["g'4 c'4"]

  test "\\octaveCheck corrects the notes after it":
    check voices("\\relative c' { c4 \\octaveCheck c'' g' }") == @["c'4 g''4"]
    check voices("\\relative c' { c4 \\octaveCheck b, g' }") == @["c'4 g4"]
    check voices("\\relative c' { c4 { \\octaveCheck c'' } g' }") == @["c'4 g''4"]
    check voices("\\relative c' { c4 \\relative c' { \\octaveCheck c''' c } d }") ==
      @["c'4 c'''4 d'4"]

  test "an octave check that passes changes nothing":
    check voices("\\relative c' { c4 g' \\octaveCheck g' a }") == @["c'4 g'4 a'4"]
    check voices("\\relative c' { c4 \\octaveCheck b g' }") == @["c'4 g'4"]

  test "braces inside \\relative change nothing":
    check voices("\\relative c' { c4 { g' } c }") == @["c'4 g'4 c''4"]

  test "a variable depends on where it is used":
    check voices("mel = { c4 } \\relative c' { g'4 \\mel \\mel }") == @["g'4 c''4 c''4"]

suite "bare durations":
  test "they repeat the note or chord before":
    check voices("\\relative c' { c'4 8 g'4 8 }") == @["c''4 c''8 g''4 g''8"]
    check voices("{ <c' e'>4 8 }") == @["<c' e'>4 <c' e'>8"]

  test "rests in between do not matter":
    check voices("{ c'4 R2. 8 d' }") == @["c'4 R2. c'8 d'8"]
    check voices("{ c'4 e'\\rest 8 d' }") == @["c'4 e'4\\rest c'8 d'8"]

  test "the note may be outside of the block":
    check voices("mel = { 8 d' } { e'4 \\mel }") == @["e'4 e'8 d'8"]
    check voices("{ e'4 \\relative c'' { 8 c } }") == @["e'4 e'8 c''8"]
    check voices("{ c'4 { e' } 8 }") == @["c'4 e'4 e'8"]

  test "there has to be a note":
    expect ExportError:
      discard voices("{ r4. 4 c' }")
    # LilyPond crashes on this one
    expect ExportError:
      discard voices("{ c'4 <> 8 8 }")

suite "scores":
  test "each piece outside of a block is a score":
    check voices("{ c4 } \\score { { d } } \\new Staff { e }") == @["c4", "d4", "e4"]

  test "so is each piece in a book":
    check voices("\\book { { c4 } \\bookpart { \\score { { d } } { e } } }") ==
      @["c4", "d4", "e4"]

  test "a book cannot be inside of other music":
    expect ExportError:
      discard voices("{ c4 \\book { { d } } }")

  test "a score does not go on with the note of the one before":
    expect ExportError:
      discard voices("{ c4 } { 8 }")

  test "a score without notes and rests is left out":
    check voices("{ } { c4 } { \\key d \\major }") == @["c4"]
    check voices("{ R1 }") == @["R1"]

suite "everything else":
  test "ties, keys, times, pickups and clefs stay where they are":
    check voices(
      "\\relative { \\clef bass \\key d \\major \\time 3/4 \\partial 4 c4 ~ c }"
    ) == @["\\clef \"bass\" \\key d \\major \\time 3/4 \\partial 4 c4 ~ c4"]

  test "what takes no time and holds no notes is left out":
    check voices("{ c4 <> s1*0 \\skip 1*0 s1 }") == @["c4 s1"]

suite "written out repeats":
  test "\\repeat unfold writes the same pitches each time":
    check voices("\\relative c' { \\repeat unfold 2 { c4 g' c } d1 }") ==
      @["c'4 g'4 c''4 c'4 g'4 c''4 d''1"]
    check voices("{ e'4 \\repeat unfold 2 { 8 d' } }") == @["e'4 e'8 d'8 e'8 d'8"]
    check voices("{ \\repeat unfold 2 { \\repeat unfold 2 c'8 d' } }") ==
      @["c'8 c'8 d'8 c'8 c'8 d'8"]

  test "music is played at least once":
    check voices("{ \\repeat unfold 0 { c'4 } d' }") == @["c'4 d'4"]
    check voices("{ \\repeat volta 1 { c'4 } d' }") == @["c'4 d'4"]
    check voices("{ \\repeat volta 1 c'4 \\alternative { d' } }") == @["c'4 d'4"]

  test "without \\volta, the first ending makes up for those that are missing":
    check voices("\\relative c' { \\repeat unfold 4 c4 \\alternative { d e } f }") ==
      @["c'4 d'4 c'4 d'4 c'4 d'4 c'4 e'4 f'4"]
    check voices("{ \\repeat unfold 2 c'4 \\alternative { d' } }") ==
      @["c'4 d'4 c'4 d'4"]

  test "the octave of an ending counts from the one written before it":
    check voices(
      "\\relative c' { \\repeat unfold 2 { c'2 } \\alternative { { g'2 } { c,2 } } d1 }"
    ) == @["c''2 g''2 c''2 c''2 d''1"]

  test "\\volta says which endings are played":
    check voices(
      "{ \\repeat unfold 4 { c'4 \\alternative { \\volta 1,3 d' \\volta 2 e' \\volta 4 f' } } }"
    ) == @["c'4 d'4 c'4 e'4 c'4 d'4 c'4 f'4"]
    # An ending without it is played every time if others have one.
    check voices("{ \\repeat unfold 2 c'4 \\alternative { \\volta 1 d' e' } }") ==
      @["c'4 d'4 e'4 c'4 e'4"]

suite "repeat signs":
  test "\\repeat volta puts signs around the music":
    check voices("\\relative c' { c1 \\repeat volta 2 { g'1 } c }") ==
      @["c'1 |: g'1 :| c''1"]
    check voices("{ \\repeat volta 4 { c'1 } }") == @["|: c'1 :|x4"]

  test "all endings but the last go back":
    check voices("{ \\repeat volta 2 c'1 \\alternative { d' e' } f' }") ==
      @["|: c'1 [1 d'1 :| [2 e'1 ] f'1"]
    check voices("{ \\repeat volta 4 c'1 \\alternative { d' e' } f' }") ==
      @["|: c'1 [1,2,3 d'1 :|x4 [4 e'1 ] f'1"]

  test "the last ending goes back too if it is played before":
    check voices("{ \\repeat volta 2 c'1 \\alternative { d' } }") ==
      @["|: c'1 [1,2 d'1 :|"]
    check voices(
      "{ \\repeat volta 4 c'1 \\alternative { \\volta 1,3 d' \\volta 2,4 e' } }"
    ) == @["|: c'1 [1,3 d'1 :|x4 [2,4 e'1 :|x4"]

  test "an ending without notes has no bracket":
    check voices("{ \\repeat volta 2 c'1 \\alternative { d' { } } e' }") ==
      @["|: c'1 [1 d'1 :| [ e'1"]
    check voices("{ \\repeat volta 2 c'1 \\alternative { { } d' } e' }") ==
      @["|: c'1 :| [2 d'1 ] e'1"]

  test "several endings without notes give a single sign":
    check voices("{ \\repeat volta 3 c'1 \\alternative { d' { } e' } }") ==
      @["|: c'1 [1 d'1 :|x3 [3 e'1 ]"]
    check voices("{ \\repeat volta 3 c'1 \\alternative { { } { } d' } }") ==
      @["|: c'1 :|x3 [3 d'1 ]"]
    check voices("{ \\repeat volta 2 c'1 \\alternative { { } { } } d' }") ==
      @["|: c'1 :| d'1"]

  test "the sign before the endings only counts the times without one":
    check voices("{ \\repeat volta 3 c'1 \\alternative { { } d' e' } }") ==
      @["|: c'1 :| [2 d'1 :|x3 [3 e'1 ]"]

  test "an \\alternative may be empty":
    check voices("{ \\repeat volta 2 { c'1 \\alternative { } } }") == @["|: c'1 :|"]

  test "both types can be combined":
    check voices("{ \\repeat volta 2 { \\repeat unfold 2 c'4 } }") == @["|: c'4 c'4 :|"]
    check voices("{ \\repeat unfold 2 { \\repeat volta 2 c'4 } }") ==
      @["|: c'4 :| |: c'4 :|"]

  test "but not all of LilyPond's repeats are supported":
    for (source, message) in [
      (
        "{ \\repeat volta 2 { c'1 \\repeat volta 2 d'1 } }",
        "a \\repeat volta inside of another one is not supported yet",
      ),
      (
        "{ \\repeat volta 2 { c'1 \\alternative { d' e' } f' } }",
        "\\alternative is only supported at the end of a \\repeat",
      ),
      (
        "{ \\repeat volta 3 c'1 \\alternative { \\volta 2 { } \\volta 1,3 d' } }",
        "the endings of \\repeat volta 3 are not supported yet",
      ),
      (
        "{ \\repeat volta 2 { c'1 \\volta 1 d' } }",
        "\\volta is only supported inside of \\alternative",
      ),
      (
        "{ \\repeat unfold 2 c'1 \\alternative { d' e' f' } }",
        "\\repeat unfold 2 has 3 endings",
      ),
      (
        "{ \\repeat volta 3 c'1 \\alternative { \\volta 1 d' \\volta 3 e' } }",
        "the endings of \\repeat volta 3 are not supported yet",
      ),
      (
        "{ \\repeat volta 2 c'1 \\alternative { \\volta 2 d' \\volta 1 e' } }",
        "the endings of \\repeat volta 2 are not supported yet",
      ),
      (
        "{ \\repeat volta 2 { } }",
        "a \\repeat volta without notes is not supported yet",
      ),
    ]:
      try:
        discard voices(source)
        checkpoint "no ExportError for: " & source
        fail()
      except ExportError as e:
        check e.msg == message
