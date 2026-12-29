import std/[sequtils, strutils]
import unittest2
import lilypad/[commands, lexer, music, parser]

proc parsed(source: string): string =
  parse(source).music.join(" ")

proc warnings(source: string): seq[string] =
  for warning in parse(source).warnings:
    result.add $warning

proc unsupported(source: string): seq[string] =
  for warning in parse(source).warnings:
    if warning.unsupported != "":
      result.add warning.unsupported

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

  test "a note can be longer than a whole note":
    check parsed("{ c4 d\\breve. e f\\longa*2 g\\maxima }") ==
      "{ c4 d\\breve. e\\breve. f\\longa*2 g\\maxima }"

  test "a bare duration repeats the note before it":
    check parsed("{ c'8 8 8. d }") == "{ c'8 8 8. d8. }"
    check parsed("{ c'4 \\breve 1 }") == "{ c'4 \\breve 1 }"
    check parsed("{ c8 \\f 8 8 d }") == "{ c8 8 8 d8 }"

  test "a repeated note can be tied":
    check parsed("{ c4~ 8~ 8 }") == "{ c4 ~ 8 ~ 8 }"

suite "chords":
  test "a chord has several pitches and one duration":
    check parsed("{ <c e g>4 <d, fis'>8. }") == "{ <c e g>4 <d, fis'>8. }"

  test "a missing duration carries over between chords and notes":
    check parsed("{ c8 <d f> e <f a>2 g }") == "{ c8 <d f>8 e8 <f a>2 g2 }"

  test "a bare duration repeats the chord before it":
    check parsed("{ <c e>4 8 }") == "{ <c e>4 8 }"

  test "a chord can be tied":
    check parsed("{ <c e>4~ <c e> }") == "{ <c e>4 ~ <c e>4 }"

  test "a chord with one pitch is a note":
    check parsed("{ <c>4 }") == "{ c4 }"

  test "a chord can stand wherever a note can":
    check parsed("mel = <c e>4\n{ \\mel }") == "{ <c e>4 }"
    check parsed("{ \\repeat unfold 4 <c e>8 }") == "{ \\repeat unfold 4 { <c e>8 } }"
    check parsed("\\relative <c' e>4") == "\\relative { <c' e>4 }"

  test "a chord without pitches takes no time, but its duration carries over":
    check parsed("{ <>\\p c8 <> d }") == "{ <> c8 <> d8 }"
    check parsed("{ <>2 c }") == "{ <> c2 }"

  test "a chord without pitches needs no duration after a skipped block":
    check parsed("harm = \\chordmode { c1 } { <>\\p c'4 }") == "{ <> c'4 }"

  test "what follows a chord without pitches does not go to the note before it":
    checkFails("{ c4 <>~ d }", 1, 8, "a tie has to follow a note")
    checkFails("{ c4 <>\\p ~ d }", 1, 11, "a tie has to follow a note")
    checkFails("{ c4 <>\\rest d }", 1, 8, "\\rest has to follow a note")

  test "a chord without pitches can be the music of a command":
    check parsed("{ \\fixed c'' <> d4 }") == "{ \\fixed c'' { <> } d4 }"
    check parsed("{ \\repeat unfold 2 <>4 }") == "{ \\repeat unfold 2 { <> } }"

  test "marks on a chord are skipped with a warning":
    check parsed("{ <c e>4-.( <d f>)^\"hi\" }") == "{ <c e>4 <d f>4 }"

  test "marks inside a chord are skipped with a warning":
    check parsed("{ <c-1 es!-> g\\5>4 }") == "{ <c ees g>4 }"
    check warnings("{ <c-1 es!-> g\\5>4 }") ==
      @[
        "1:5: warning: skipped articulation, fingering or text (2 times)",
        "1:10: warning: skipped cautionary accidental",
        "1:15: warning: skipped unknown command \\5",
      ]

  test "tweaks inside a chord are skipped with a warning":
    check parsed("{ <c \\tweak color #red e>4 }") == "{ <c e>4 }"
    check warnings("{ <c \\tweak color #red e>4 }") ==
      @["1:6: warning: skipped unknown command \\tweak"]

  test "anything else inside a chord is an error":
    checkFails("{ <c4 e>4 }", 1, 5, "a chord can only hold pitches")
    checkFails("{ <c <e g> >4 }", 1, 6, "a chord can only hold pitches")
    checkFails("{ <c { e }>4 }", 1, 6, "a chord can only hold pitches")
    checkFails("mel = { d4 } { <c \\mel>4 }", 1, 19, "a chord can only hold pitches")
    checkFails("{ <c r>4 }", 1, 6, "unknown note name \"r\"")

  test "\\rest does not go with a chord":
    checkFails("{ <c e>4\\rest }", 1, 9, "\\rest has to follow a note")
    checkFails("{ <c\\rest e>4 }", 1, 5, "\\rest has to follow a note")

  test "an unclosed chord is reported where it opens":
    checkFails("{ c4 <c e", 1, 6, "unclosed <")

  test "ties inside a chord stop the parser":
    checkFails("{ <c~ e>4 <c g> }", 1, 5, "ties inside a chord are not supported yet")

  test "repeating a chord with q stops the parser":
    checkFails("{ <c e>4 q }", 1, 10, "repeating a chord with q is not supported yet")
    checkFails(
      "{ <c e>4 \\omit q8 }", 1, 16, "repeating a chord with q is not supported yet"
    )

suite "rests":
  test "rests, full-measure rests and spacers differ":
    check parsed("{ r4 R1 s2. }") == "{ r4 R1 s2. }"

  test "a skip takes up time but does not change the next duration":
    check parsed("{ c8 \\skip 2 d \\skip 2*8 e }") == "{ c8 \\skip 2 d8 \\skip 2*8 e8 }"

  test "a note with \\rest is a rest that keeps its pitch":
    # LilyPond counts it when it works out the next octave in \relative.
    check parsed("{ b'4\\rest c }") == "{ b'4\\rest c4 }"
    check warnings("{ b4\\rest c }").len == 0

  test "\\rest needs a note":
    checkFails("{ r4 \\rest }", 1, 6, "\\rest has to follow a note")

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
    checkFails("{ \\time 4/00 c1 }", 1, 11, "zero")

  test "a pickup keeps its length and does not change the next duration":
    check parsed("{ \\partial 8*3 c4 \\partial 2 d }") ==
      "{ \\partial 8*3 c4 \\partial 2 d4 }"
    check warnings("{ \\partial 4 c4 }").len == 0

  test "a pickup needs a length":
    checkFails("{ \\partial c4 }", 1, 12, "unexpected word")

  test "a clef's name may be quoted":
    check parsed("{ \\clef treble \\clef \"bass_8\" }") ==
      "{ \\clef \"treble\" \\clef \"bass_8\" }"

suite "relative":
  test "octaves stay as written":
    check parsed("\\relative c'' { c4 g' }") == "\\relative c'' { c4 g'4 }"

  test "the reference pitch may be missing":
    check parsed("\\relative { c''4 }") == "\\relative { c''4 }"

  test "relative blocks can be nested":
    check parsed("\\relative c' { c4 \\relative { d } }") ==
      "\\relative c' { c4 \\relative { d4 } }"

  test "relative needs music":
    checkFails("{ \\relative c' }", 1, 16, "expected music after \\relative")

suite "absolute and fixed":
  test "an absolute block stays apart from the relative music around it":
    check parsed("\\relative c' { c4 \\absolute { c''4 d'' } e4 }") ==
      "\\relative c' { c4 \\absolute { c''4 d''4 } e4 }"

  test "a fixed block keeps its reference pitch":
    check parsed("{ \\fixed c' { c4 d } }") == "{ \\fixed c' { c4 d4 } }"
    check parsed("mel = \\fixed c' { c4 d }\n\\mel") == "\\fixed c' { c4 d4 }"

  test "a fixed block needs its reference pitch":
    checkFails("{ \\fixed { c4 } }", 1, 10, "unexpected {")

suite "languages":
  test "English note names":
    check parsed(
      "\\language \"english\" { cs4 bf c-sharp fss bff dx e-flat ef es a-natural }"
    ) == "{ cis4 bes4 cis4 fisis4 beses4 disis4 ees4 ees4 eis4 a4 }"

  test "in German, b is flat and h is not":
    check parsed("\\language \"deutsch\" { b4 h heses his es as asas }") ==
      "{ bes4 b4 beses4 bis4 ees4 aes4 aeses4 }"

  test "a name from another language is an error":
    checkFails("{ cs4 }", 1, 3, "unknown note name \"cs\"")
    checkFails("\\language \"english\" { cis4 }", 1, 23, "unknown note name \"cis\"")

  test "the older way of including a language file works too":
    check parsed("\\include \"english.ly\" { bf4 }") == "{ bes4 }"

  test "the language can change on the way":
    check parsed("\\language \"deutsch\" { h4 } \\language \"nederlands\" { b }") ==
      "{ b4 } { b4 }"

  test "a language that is not supported is an error":
    checkFails("\\language \"italiano\" { do4 }", 1, 11, "italiano")
    checkFails("\\include \"italiano.ly\" { do4 }", 1, 10, "italiano")
    checkFails("\\include \"bagpipe.ly\" { a4 }", 1, 10, "bagpipe")

  test "a saved language comes back":
    check parsed("\\languageSaveAndChange \"deutsch\" { h4 b } \\languageRestore { b }") ==
      "{ b4 bes4 } { b4 }"
    checkFails("\\languageRestore", 1, 1, "no language to restore")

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
    check parsed("name = Violin { c4 }") == "{ c4 }"
    check parsed("stacc = -. { c4 }") == "{ c4 }"
    check parsed("big = ##t { c4 }") == "{ c4 }"

  test "a name without a value is an error":
    checkFails("mel { c4 }", 1, 5, "expected = after mel")
    checkFails("mel = ", 1, 7, "unexpected end of input")

  test "a variable can be used with a dollar sign":
    check parsed("mel = { c'4 }\n{ e'4 $mel d' }") == "{ e'4 { c'4 } d'4 }"
    check parsed("mel = { c'4 }\n{ \\tag #'x $mel \\foo $mel }") == "{ { c'4 } { c'4 } }"
    check warnings("{ c4 $foo }") == @["1:6: warning: skipped Scheme expression"]

suite "score and contexts":
  test "a score block is looked through":
    check parsed("\\score { { c4 } }") == "{ { c4 } }"

  test "a book holds its scores apart":
    let scores = "\\score { { c4 } } \\score { { d4 } }"
    check parsed("\\book { \\paper { } " & scores & " }") ==
      "\\book { { { c4 } } { { d4 } } }"
    check parsed("\\book { \\bookpart { " & scores & " } }") ==
      "\\book { \\book { { { c4 } } { { d4 } } } }"
    check warnings("\\book { " & scores & " }").len == 0

  test "a book needs a block":
    checkFails("\\book c4", 1, 7, "unexpected word")

  test "a context is looked through":
    check parsed("\\new Staff { c4 }") == "{ c4 }"
    check parsed("\\new Voice = \"solo\" \\relative c' { c4 }") == "\\relative c' { c4 }"
    check parsed("\\context Staff = up { c4 }") == "{ c4 }"

  test "contexts can be nested":
    check parsed("\\new Staff \\new Voice { c4 }") == "{ c4 }"

  test "a context needs a type and music":
    checkFails("\\new { c4 }", 1, 6, "unexpected {")
    checkFails("{ \\new Staff }", 1, 14, "expected music after \\new")

suite "unknown commands":
  test "an unknown command is skipped with a warning":
    check parsed("{ c4 \\stemUp d }") == "{ c4 d4 }"
    check warnings("{ c4 \\stemUp d }") ==
      @["1:6: warning: skipped unknown command \\stemUp"]

  test "each command is reported once, where it first appears":
    check warnings("{ \\stemUp c4\n\\break \\stemUp d \\stemUp }") ==
      @[
        "1:3: warning: skipped unknown command \\stemUp (3 times)",
        "2:1: warning: skipped unknown command \\break",
      ]

  test "its arguments are skipped too":
    for command in [
      "\\bar \"|.\"", "\\tempo \"Allegro\" 4. = 60", "\\ottava #1",
      "\\override NoteHead.color = #red", "\\override Stem.length = -3.5",
      "\\override Stem #'length-fraction = #(magstep -4)",
      "\\override Stem.length =\n #3", "\\unset Staff.foo",
      "\\set Staff.midiInstrument = \"flute\"", "\\change Staff = \"up\"",
      "\\tweak color #red", "\\change Staff = up",
      "\\set Staff.instrumentName = Violin", "\\tempo \\markup { x } 4 = 60",
      "\\tempo 4 = 60-72", "\\set Timing.beatStructure = 2,1,2",
      "\\offset positions #'(1 . 2) Beam", "\\tag #'part", "\\mark \\default",
      "\\mark 3", "\\slurDashPattern 0.5 0.75", "\\revert Stem #'length",
      "\\accidentalStyle modern",
    ]:
      check parsed("{ " & command & " c4 }") == "{ c4 }"
      check warnings("{ " & command & " c4 }").len == 1

  test "its warning says if the notes are wrong without it":
    let warnings = parse("{ \\tuplet 3/2 { c8 d e( } \\break }").warnings
    check warnings.mapIt(it.unsupported) == @["\\tuplet", "", ""]

  test "so do settings that change the bars":
    check unsupported("{ \\set Timing.measureLength = #3/4 c4 }") ==
      @["\\set measureLength"]
    check unsupported("{ \\set Score.measurePosition = #(ly:make-moment -1/4) c4 }") ==
      @["\\set measurePosition"]
    check unsupported("{ \\set Staff.fontSize = #1 \\set Timing.timing = ##f c4 }") ==
      @["\\set timing"]
    check unsupported(
      "{ \\set Staff.fontSize = #1 \\set Timing.beatStructure = 2,1 c4 }"
    ).len == 0
    check parsed("{ \\set Timing.measureLength = #3/4 c4 }") == "{ c4 }"

  test "the same settings count in \\layout and \\with":
    let layout = "{ c4 }\n\\layout { \\context { \\Score measureLength = #3/4 } }"
    check unsupported(layout) == @["setting measureLength in \\layout"]
    check "2:29: warning: skipped setting measureLength in \\layout" in warnings(layout)
    check unsupported("\\new Score \\with { timing = ##f } { c4 }") ==
      @["setting timing in \\with"]

  test "but not where they do not change the bars":
    for settings in [
      "\\midi { \\context { \\Score measureLength = #3/4 } }",
      "\\header { timing = \"x\" }",
      "\\layout { \\context { \\Score \\omit BarNumber } }",
    ]:
      check warnings(settings & " { c4 }").len == 0

  test "so do functions that the file defines, if they are used":
    let triplet =
      "triplet = #(define-music-function (m) (ly:music?) #{ \\tuplet 3/2 $m #})\n"
    check unsupported(triplet & "{ \\triplet { c8 d e } }") ==
      @["the music function \\triplet"]
    check unsupported(triplet & "{ c8 d e }").len == 0
    check unsupported(triplet & "triplet = #3 { \\triplet c8 }").len == 0

  test "other values in Scheme do not":
    check unsupported("red = #(rgb-color 1 0 0) { \\red c4 }").len == 0
    check unsupported(
      "dolce = #(define-event-function () () #{ ^\\markup \"dolce\" #}) { c4\\dolce }"
    ).len == 0

  test "some change the notes or bars":
    for command in [
      "transpose", "tuplet", "grace", "chordmode", "cadenzaOn", "include", "timeAbbrev",
      "compoundMeter", "unfolded",
    ]:
      check command.changesMusic
    for command in ["", "stemUp", "tempo", "bar", "tag", "lyricmode"]:
      check not command.changesMusic

  test "music it wraps is kept":
    check parsed("{ \\tuplet 3/2 { c8 d e } }") == "{ { c8 d8 e8 } }"
    check parsed("{ \\tuplet 3/2 8. { c8 } }") == "{ { c8 } }"
    check parsed("{ \\repeat percent 2 { c8 } }") == "{ { c8 } }"

  test "pitches that are arguments are not notes":
    check parsed("\\transpose c d' { e4 }") == "{ e4 }"
    check parsed("{ \\transposition bes, c4 }") == "{ c4 }"

  test "a misspelled note after a command is still an error":
    checkFails("{ \\break ciss4 }", 1, 10, "unknown note name \"ciss\"")
    checkFails("{ \\repeat unfold 4 ciss4 }", 1, 20, "unknown note name \"ciss\"")
    checkFails("{ \\tweak color #red ciss4 }", 1, 21, "unknown note name \"ciss\"")
    checkFails("{ \\omit Stem cih4 }", 1, 14, "unknown note name \"cih\"")

  test "a rest after a command is kept":
    check parsed("{ \\stemUp r8 \\unset Staff.foo s4 \\break R1 }") == "{ r8 s4 R1 }"

  test "a word may follow the Scheme argument":
    check parsed("{ \\shape #'((0 . 0)) Slur c4 }") == "{ c4 }"

  test "arguments end with the line":
    check parsed("short = \\once \\override Stem.length = #3\nmel = { c4 }\n\\mel") ==
      "{ c4 }"
    check parsed("short = \\revert Stem.length\nmel = { c4 }\n\\mel") == "{ c4 }"
    check parsed("mark = \\fermata\nmel = { c4 }\n\\mel") == "{ c4 }"
    check parsed("mark = \\fermata\n\\score { { c4 } }") == "{ { c4 } }"
    check parsed("free = \\cadenzaOn\n{ c4 }") == "{ c4 }"

  test "a variable's music may come after skipped commands":
    check parsed("mel = \\transpose c d { e4 }\n\\mel") == "{ e4 }"
    check parsed("mel = \\transpose c d\n{ e4 }\n\\mel") == "{ e4 }"
    check parsed("mel = \\transpose c d\n\\relative c' { e4 }\n{ \\mel }") ==
      "{ \\relative c' { e4 } }"
    check parsed("mel = \\tag \"x\" { c4 }\n{ e4 \\mel }") == "{ e4 { c4 } }"

  test "a variable without music counts as unknown":
    let source = "mark = \\fermata\n\\relative { c4 \\mark }"
    check parsed(source) == "\\relative { c4 }"
    check "2:16: warning: skipped unknown command \\mark" in warnings(source)

  test "a variable may use its own earlier value":
    check parsed("mel = { c4 } mel = { \\mel d } \\mel") == "{ { c4 } d4 }"

  test "a file to include is not followed":
    check warnings("\\include \"articulate.ly\" { c4 }") ==
      @["1:1: warning: skipped unknown command \\include"]

suite "repeats":
  test "a repeat keeps its type, its count and its music":
    check parsed("{ \\repeat volta 2 { c4 d } }") == "{ \\repeat volta 2 { c4 d4 } }"
    check parsed("{ \\repeat \"unfold\" 4 c8 d }") == "{ \\repeat unfold 4 { c8 } d8 }"

  test "the endings belong to it, inside or outside of its braces":
    let expected = "\\repeat volta 2 { c4 \\alternative { { d4 } { e4 } } }"
    check parsed("\\repeat volta 2 { c4 } \\alternative { { d4 } { e4 } }") == expected
    check parsed("\\repeat volta 2 { c4 \\alternative { { d4 } { e4 } } }") == expected
    check parsed("mel = \\repeat volta 2 c4 \\alternative { { d4 } { e4 } }\n\\mel") ==
      expected

  test "the endings can be single notes or a variable":
    check parsed("\\repeat unfold 2 c4 \\alternative { d e }") ==
      "\\repeat unfold 2 { c4 \\alternative { d4 e4 } }"
    check parsed("ends = { { d4 } { e4 } }\n\\repeat unfold 2 c4 \\alternative \\ends") ==
      "\\repeat unfold 2 { c4 \\alternative { { d4 } { e4 } } }"

  test "marks after a single note belong to that note":
    check parsed("{ \\repeat unfold 2 c4-. ~ c }") == "{ \\repeat unfold 2 { c4 ~ } c4 }"
    check parsed("{ \\repeat unfold 2 c4\\rest c }") ==
      "{ \\repeat unfold 2 { c4\\rest } c4 }"
    checkFails("{ \\repeat unfold 2 { c4 } ~ c }", 1, 27, "a tie has to follow a note")

  test "marks and commands on a single note belong to it too":
    let marks = [
      "\\fermata", "\\p\\<", "\\bendAfter #-4", "\\mySfz", "-\\tweak color #red -.",
      "^\\markup \\bold \"a\"", "-#(make-music 'ArticulationEvent)",
    ]
    for mark in marks:
      checkpoint mark
      check parsed(
        "mySfz = #(make-dynamic-script \"sfz\")\n{ \\repeat unfold 2 c4" & mark &
          " ~ c }"
      ) == "{ \\repeat unfold 2 { c4 ~ } c4 }"
    check parsed("\\repeat volta 2 c4\\fermata\\p \\alternative { d e }") ==
      "\\repeat volta 2 { c4 \\alternative { d4 e4 } }"
    check parsed("{ \\repeat unfold 2 c4-- \\clef bass d }") ==
      "{ \\repeat unfold 2 { c4 } \\clef \"bass\" d4 }"

  test "\\volta says when an ending is played":
    let music = "\\alternative { \\volta 1,3 { d4 } \\volta 2 { e4 } }"
    check parsed("\\repeat volta 3 { c4 " & music & " }") ==
      "\\repeat volta 3 { c4 " & music & " }"
    checkFails("{ \\volta { c4 } }", 1, 10, "unexpected {")

  test "they need no warning":
    check warnings("\\repeat volta 2 c4 \\alternative { \\volta 1 d4 \\volta 2 e4 }").len ==
      0

  test "the numbers can be written in Scheme":
    check parsed("{ \\repeat unfold #2 { c4 } }") == "{ \\repeat unfold 2 { c4 } }"
    check parsed(
      "\\repeat volta $3 { c4 \\alternative { \\volta #'(1 2) d4 \\volta #'(3) e4 } }"
    ) == "\\repeat volta 3 { c4 \\alternative { \\volta 1,2 { d4 } \\volta 3 { e4 } } }"
    checkFails(
      "{ \\repeat unfold #(+ 1 1) { c4 } }", 1, 18,
      "the Scheme expression \"#(+ 1 1)\" is not supported here",
    )
    checkFails(
      "{ \\volta #'() { c4 } }", 1, 10,
      "the Scheme expression \"#\\'()\" is not supported here",
    )

  test "\\unfoldRepeats writes out all repeats inside of it":
    check parsed("\\unfoldRepeats { \\repeat volta 2 { c4 \\repeat volta 3 d } }") ==
      "{ \\repeat unfold 2 { c4 \\repeat unfold 3 { d4 } } }"
    check parsed("mel = \\repeat volta 2 c4\n{ \\unfoldRepeats \\mel \\mel }") ==
      "{ \\repeat unfold 2 { c4 } \\repeat volta 2 { c4 } }"
    check warnings("\\unfoldRepeats { c4 }").len == 0

  test "\\unfoldRepeats can be for some types of repeats only":
    for types in ["volta", "tremolo,volta", "#'volta", "#'(volta tremolo)"]:
      check parsed("\\unfoldRepeats " & types & " \\repeat volta 2 c4") ==
        "\\repeat unfold 2 { c4 }"
    for types in ["tremolo", "percent,tremolo", "#'(tremolo)"]:
      check parsed("\\unfoldRepeats " & types & " \\repeat volta 2 c4") ==
        "\\repeat volta 2 { c4 }"

  test "other types of repeats are not supported":
    for kind in ["percent", "tremolo", "segno"]:
      check unsupported("{ \\repeat " & kind & " 4 { c16 } }") == @["\\repeat " & kind]

suite "marks on notes":
  test "slurs and beams are skipped with a warning":
    check parsed("{ c8([ d]) e( f) }") == "{ c8 d8 e8 f8 }"
    check warnings("{ c8([ d]) e( f) }") ==
      @["1:5: warning: skipped slur (2 times)", "1:6: warning: skipped beam"]

  test "articulations, fingerings and texts are skipped with a warning":
    check parsed("{ c4-. d-> e-1 f^\"hi\" g_- a-^ b-! }") == "{ c4 d4 e4 f4 g4 a4 b4 }"
    check warnings("{ c4-. d-> e-1 f^\"hi\" }") ==
      @["1:5: warning: skipped articulation, fingering or text (4 times)"]

  test "cautionary accidentals and tremolos are skipped with a warning":
    check parsed("{ cis!4 d'?8 e4:16 }") == "{ cis4 d'8 e4 }"
    check warnings("{ cis!4 d'?8 e4:16 }") ==
      @[
        "1:6: warning: skipped cautionary accidental (2 times)",
        "1:16: warning: skipped tremolo",
      ]

  test "a note can have several cautionary accidentals":
    check parsed("{ cis!?4 d'!!8 e??= }") == "{ cis4 d'8 e=8 }"
    check "1:6: warning: skipped cautionary accidental (3 times)" in
      warnings("{ cis!?4 d'!!8 e??= }")

  test "a text needs no quotes if it is a single word":
    check parsed("{ d8^cresc e'_dim }") == "{ d8 e'8 }"
    check warnings("{ d8^cresc e'_dim }") ==
      @["1:5: warning: skipped articulation, fingering or text (2 times)"]

  test "octave checks are kept":
    check parsed("{ c'4 e'='4 f'!=,8 g= }") == "{ c'4 e'='4 f'=,8 g=8 }"
    check parsed("{ c'4 \\octaveCheck c' }") == "{ c'4 \\octaveCheck c' }"
    check warnings("{ c'4 e'='4 \\octaveCheck e' }").len == 0

  test "\\octaveCheck needs a pitch":
    checkFails("{ \\octaveCheck 4 }", 1, 16, "unexpected integer")

  test "the second pitch of a trill is not a note":
    let source = "{ \\pitchedTrill c'2 \\startTrillSpan es' d'4 \\startTrillSpan e' }"
    check parsed(source) == "{ c'2 d'4 e'4 }"

  test "the second pitch of a trill may have a duration or be a chord":
    check parsed("{ \\pitchedTrill c'2 \\startTrillSpan d'4 g' }") == "{ c'2 g'4 }"
    check parsed("{ \\pitchedTrill c'2 \\startTrillSpan <d' f'> g'4 }") == "{ c'2 g'4 }"
    check parsed("{ \\pitchedTrill c'2 \\startTrillSpan <d'>4 g' }") == "{ c'2 g'4 }"

  test "a tie may come after other marks":
    check parsed("{ c4->)\\mf~ c }") == "{ c4 ~ c4 }"

suite "parts without music":
  test "titles and layout are skipped without a warning":
    for part in [
      "\\header { title = \"x\" { } }", "\\paper { }", "\\midi { }",
      "\\layout { \\context { \\Score } }", "\\markup { a b { c } }", "\\markup \"x\"",
      "\\markup \\bold \\italic \"x\"",
    ]:
      check parsed(part & " { c4 }") == "{ c4 }"
      check warnings(part & " { c4 }").len == 0

  test "markup ends after its text":
    for markup in [
      "\\markup \\dynamic f", "\\markup \\bold a", "\\markup \\italic rit.",
      "\\markup (rit.)", "\\markup \\fontsize #2 \\bold { a b }", "\\markup a",
      "\\markup \\left-align f", "\\markup \\normal-size-super f",
      "\\markup \\with-url #\"x\" \"y\"", "\\markup \\fraction 1 2",
      "\\markup \\combine \"x\" { y }", "\\markuplist { a b }",
      "\\markup \\column { a \\bold b }",
    ]:
      check parsed("{ c4^" & markup & " d }") == "{ c4 d4 }"

  test "markup without a text ends after its arguments":
    for markup in [
      "\\markup \\null", "\\markup \\vspace #1", "\\markup \\vspace 1",
      "\\markup \\musicglyph #\"scripts.segno\"",
      "\\markup \\musicglyph \"scripts.segno\"", "\\markup \\italic \\sharp",
      "\\markup \\note {8.} #1", "\\markup \\score { { a } }",
    ]:
      check parsed("{ c4^" & markup & " d }") == "{ c4 d4 }"
      check parsed(markup & "\n\\score { { c4 } }") == "{ { c4 } }"
      check parsed("{ c4^" & markup & " \\key d \\major d }") ==
        "{ c4 \\key d \\major d4 }"

  test "a markup variable does not take the next note as its text":
    check parsed("dolce = \\markup { x }\n{ c4^\\markup \\dolce d }") == "{ c4 d4 }"
    check parsed("{ c4^\\markup \\definedElsewhere d }") == "{ c4 d4 }"

  test "markup can be attached to a note or a property":
    check parsed("{ c4^\\markup { a b } d }") == "{ c4 d4 }"
    check parsed("{ \\set Staff.instrumentName = \\markup { a b } d4 }") == "{ d4 }"

  test "context settings are skipped":
    check parsed("\\new Staff \\with { fontSize = #1 } { c4 }") == "{ c4 }"

  test "lyrics and chord names are skipped with a warning":
    check parsed("{ c4 } \\addlyrics { a b }") == "{ c4 }"
    check parsed("words = \\lyricmode { a b }\n{ c4 }") == "{ c4 }"
    check parsed("names = \\chordmode { c1:m7 }\n{ c4 }") == "{ c4 }"
    check warnings("{ c4 } \\addlyrics { a b }") ==
      @["1:8: warning: skipped unknown command \\addlyrics"]

  test "a context without notes is skipped":
    check parsed("harm = \\new ChordNames \\chordmode { c1 }\nmel = { c'4 }\n\\mel") ==
      "{ c'4 }"
    check parsed("{ c4 } \\new Lyrics \\lyricmode { a b }") == "{ c4 }"

  test "a duration that carries over from a skipped block is an error":
    checkFails(
      "harm = \\chordmode { c1 } { c' }", 1, 28, "last duration is in a skipped block"
    )
    check parsed("harm = \\chordmode { c1 } { c'4 d }") == "{ c'4 d4 }"
    check parsed("words = \\lyricmode { a b } { c' }") == "{ c'4 }"

  test "Scheme outside a command is skipped with a warning":
    check parsed("#(set-global-staff-size 20) { c4 }") == "{ c4 }"
    check warnings("#(foo) { c4 }") == @["1:1: warning: skipped Scheme expression"]

  test "an unclosed block is reported where it opens":
    checkFails("\\header { title = \"x\"", 1, 9, "unclosed {")

suite "more than one voice":
  test "simultaneous music stops the parser":
    checkFails(
      "\\new Staff << { c4 } >>", 1, 12, "simultaneous music is not supported yet"
    )

  test "so do the commands that mean the same":
    checkFails(
      "{ \\simultaneous { c4 e } }", 1, 3, "simultaneous music is not supported yet"
    )
    checkFails(
      "\\partCombine { c4 } { e4 }", 1, 1, "simultaneous music is not supported yet"
    )
