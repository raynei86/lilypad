import std/[sequtils, strutils, xmlparser, xmltree]
import unittest2
import lilypad/[musicxml, parser, voice]

proc convert(source: string): string =
  ## The MusicXML of the only score in `source`.
  let found = scores(parse(source).music)
  doAssert found.len == 1
  toMusicXml(found[0])

proc text(node: XmlNode, tag: string): string =
  ## What the child `tag` says. Empty if there is none.
  if node.child(tag).isNil:
    ""
  else:
    node.child(tag).innerText

proc summary(note: XmlNode): string =
  ## A note such as `C4/half.`, with ties as `~` before or after it, `+` before the further notes
  ## of a chord, and an accidental as `#1` or `#-1`. A rest is `r`, or `s` if it does not show, and
  ## one that fills the bar is `R` with its length.
  var pitch = "r"
  if not note.child("pitch").isNil:
    let written = note.child("pitch")
    pitch = written.text("step")
    if written.text("alter") != "":
      pitch.add "#" & written.text("alter")
    pitch.add written.text("octave")
  elif note.child("rest").attr("measure") == "yes":
    return "R/" & note.text("duration")
  elif note.attr("print-object") == "no":
    pitch = "s"
  result = pitch & "/" & note.text("type") & ".".repeat(note.findAll("dot").len)
  if not note.child("chord").isNil:
    result = "+" & result
  for tie in note.findAll("tie"):
    result =
      if tie.attr("type") == "stop":
        "~" & result
      else:
        result & "~"

proc bars(source: string): seq[string] =
  ## Sums up the notes and rests in each bar.
  for bar in parseXml(convert(source)).findAll("measure"):
    var notes: seq[string]
    for note in bar.findAll("note"):
      notes.add note.summary
    result.add notes.join(" ")

proc measures(source: string): seq[string] =
  ## Each measure with its number, notes, repeat signs and endings, such as
  ## `2: [1 C4/whole 1] :|x3`. One that does not count as a bar has its number in brackets.
  for measure in parseXml(convert(source)).findAll("measure"):
    var texts = @[measure.attr("number")]
    if measure.attr("implicit") == "yes":
      texts[0] = "(" & texts[0] & ")"
    texts[0].add ":"
    for node in measure:
      case node.tag
      of "note":
        texts.add node.summary
      of "barline":
        doAssert (node.attr("location") == "left") == (texts.len == 1)
        let ending = node.child("ending")
        if not ending.isNil:
          let number = ending.attr("number")
          texts.add if ending.attr("type") == "start":
            "[" & number
          else:
            number & "]"
        let sign = node.child("repeat")
        if not sign.isNil:
          let times = sign.attr("times")
          texts.add(
            if sign.attr("direction") == "forward":
              "|:"
            elif times == "":
              ":|"
            else:
              ":|x" & times
          )
      else:
        discard
    result.add texts.join(" ")

proc attributes(source: string, tag: string): seq[string] =
  ## Each `tag` with the number of its bar and the texts inside of it, such as `1: G 2` for a clef.
  for bar in parseXml(convert(source)).findAll("measure"):
    for node in bar.findAll(tag):
      var texts: seq[string]
      for child in node:
        texts.add child.innerText
      result.add bar.attr("number") & ": " & texts.join(" ")

template checkFails(source, message: string) =
  try:
    discard convert(source)
    checkpoint "no ExportError for: " & source
    fail()
  except ExportError as e:
    check e.msg == message

suite "document":
  test "a score has one part with bars":
    check convert("{ \\key d \\major <fis' a'>2. ~ <fis' a'>4 }") == """
<?xml version="1.0" encoding="UTF-8" ?>
<!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
<score-partwise version="4.0">
  <part-list>
    <score-part id="P1">
      <part-name />
    </score-part>
  </part-list>
  <part id="P1">
    <measure number="1">
      <attributes>
        <divisions>256</divisions>
        <key>
          <fifths>2</fifths>
          <mode>major</mode>
        </key>
        <time>
          <beats>4</beats>
          <beat-type>4</beat-type>
        </time>
        <clef>
          <sign>G</sign>
          <line>2</line>
        </clef>
      </attributes>
      <note>
        <pitch>
          <step>F</step>
          <alter>1</alter>
          <octave>4</octave>
        </pitch>
        <duration>768</duration>
        <tie type="start" />
        <type>half</type>
        <dot />
        <notations>
          <tied type="start" />
        </notations>
      </note>
      <note>
        <chord />
        <pitch>
          <step>A</step>
          <octave>4</octave>
        </pitch>
        <duration>768</duration>
        <tie type="start" />
        <type>half</type>
        <dot />
        <notations>
          <tied type="start" />
        </notations>
      </note>
      <note>
        <pitch>
          <step>F</step>
          <alter>1</alter>
          <octave>4</octave>
        </pitch>
        <duration>256</duration>
        <tie type="stop" />
        <type>quarter</type>
        <notations>
          <tied type="stop" />
        </notations>
      </note>
      <note>
        <chord />
        <pitch>
          <step>A</step>
          <octave>4</octave>
        </pitch>
        <duration>256</duration>
        <tie type="stop" />
        <type>quarter</type>
        <notations>
          <tied type="stop" />
        </notations>
      </note>
    </measure>
  </part>
</score-partwise>
"""

suite "notes":
  test "every length has a name":
    check bars("{ \\time 16/1 c'\\maxima c'\\longa. c'\\breve }") ==
      @["C4/maxima C4/long. C4/breve"]
    check bars("{ c'2 c'4 c'8 c'16 c'32 c'64 c'128 c'256 c'512 c'1024 c'1024 }") ==
      @[
        "C4/half C4/quarter C4/eighth C4/16th C4/32nd C4/64th C4/128th C4/256th " &
          "C4/512th C4/1024th C4/1024th"
      ]

  test "accidentals and octaves":
    check bars("{ c4 cis' ceses''' b,, }") ==
      @["C3/quarter C#14/quarter C#-26/quarter B1/quarter"]

  test "a multiplied length is written with other notes":
    check bars("{ c'4*2 c'2*3/4 c'8 }") == @["C4/half C4/quarter. C4/eighth"]
    check bars("{ c'8*5 c'4. }") == @["C4/half~ ~C4/eighth C4/quarter."]

  test "a length that no notes add up to is an error":
    checkFails "{ c'1 c'4*2/3 }", "bar 2: the length 4*2/3 is not supported yet"
    checkFails "{ c'2048 }", "bar 1: the length 2048 is not supported yet"
    checkFails "{ c'4*0 }", "bar 1: the length 4*0 is not supported yet"
    checkFails "{ c'4" & ".".repeat(70) & " }",
      "bar 1: the length 4" & ".".repeat(70) & " is not supported yet"

  test "a pitch outside of what MusicXML allows is an error":
    checkFails "{ c,,,, }", "bar 1: MusicXML has no octave for the note c,,,,"
    checkFails "{ c''''''' }", "bar 1: MusicXML has no octave for the note c'''''''"

suite "bars":
  test "a barline follows when a bar is full":
    check bars("{ c'2 d' e'1 f'4 }") == @["C4/half D4/half", "E4/whole", "F4/quarter"]
    check bars("{ \\time 3/8 c'4 d'8 e'4. }") == @[
      "C4/quarter D4/eighth", "E4/quarter."
    ]

  test "a note over the barline is split and tied":
    check bars("{ c'2. d'2 e' }") == @["C4/half. D4/quarter~", "~D4/quarter E4/half"]
    check bars("{ \\time 2/4 <c' e'>1. }") ==
      @["C4/half~ +E4/half~", "~C4/half~ ~+E4/half~", "~C4/half ~+E4/half"]

  test "a rest over the barline is split":
    check bars("{ c'2. r2 s }") == @["C4/half. r/quarter", "r/quarter s/half"]

  test "a time signature changes the length of a bar":
    check bars("{ \\time 2/4 c'2 \\time 6/8 c'2. }") == @["C4/half", "C4/half."]
    check attributes("{ \\time 2/4 c'2 \\time 6/8 c'2. }", "time") ==
      @["1: 2 4", "2: 6 8"]

  test "a time signature within a bar is an error":
    checkFails "{ c'1 c'4 \\time 3/4 d'2. }",
      "bar 2: a time signature within a bar is not supported yet"

  test "a time signature that no notes add up to is an error":
    checkFails "{ \\time 4/3 c'1 }",
      "bar 1: the time signature 4/3 is not supported yet"
    checkFails "{ \\time 0/4 c'1 }",
      "bar 1: the time signature 0/4 is not supported yet"

suite "full-measure rests":
  test "they fill each bar, whatever its length":
    check bars("{ R1*2 \\time 5/4 R1*5/4 }") == @["R/1024", "R/1024", "R/1280"]
    check bars("{ \\partial 4 R4 R1 }") == @["R/256", "R/1024"]

  test "one that does not fill the bar is a plain rest":
    check bars("{ c'2 R2 R4 }") == @["C4/half r/half", "r/quarter"]

suite "pickups":
  test "the bar before the first one has number 0 and does not count":
    let bars = parseXml(convert("{ \\partial 4 c'4 d'1 e' }")).findAll("measure")
    check bars.len == 3
    check (bars[0].attr("number"), bars[0].attr("implicit")) == ("0", "yes")
    check (bars[1].attr("number"), bars[1].attr("implicit")) == ("1", "")

  test "the time signature may come before or after it":
    for start in ["\\time 3/4 \\partial 4", "\\partial 4 \\time 3/4"]:
      check bars("{ " & start & " c'4 d'2. e' }") ==
        @["C4/quarter", "D4/half.", "E4/half."]

  test "it can shorten or end any other bar":
    check bars("{ c'1 \\partial 4 d'4 e'1 }") == @["C4/whole", "D4/quarter", "E4/whole"]
    check bars("{ c'2 \\partial 4 d'4 e'1 }") == @["C4/half D4/quarter", "E4/whole"]

  test "it can be longer than a bar":
    check bars("{ \\time 2/4 \\partial 2. c'4 d' e' f'2 }") ==
      @["C4/quarter D4/quarter E4/quarter", "F4/half"]

  test "a time signature can only follow notes in the one at the start":
    check bars("{ \\partial 2 c'4 \\time 3/4 d'4 e'2. }") ==
      @["C4/quarter D4/quarter", "E4/half."]
    checkFails "{ c'1 \\partial 2 d'4 \\time 3/4 e'4 f'2. }",
      "bar 2: a time signature within a bar is not supported yet"

  test "of two in a row, the first counts":
    check bars("{ \\partial 4 \\partial 2 c'4 d'1 }") == @["C4/quarter", "D4/whole"]
    check bars("{ c'2 \\partial 4 \\partial 8 d'4 e'1 }") ==
      @["C4/half D4/quarter", "E4/whole"]

  test "one without notes after it adds no bar":
    check bars("{ c'1 \\partial 4 }") == @["C4/whole"]

suite "ties":
  test "a tie goes to the same note only":
    check bars("{ c'4 ~ d' c' ~ c' }") ==
      @["C4/quarter D4/quarter C4/quarter~ ~C4/quarter"]
    check bars("{ c'4 ~ c'' }") == @["C4/quarter C5/quarter"]

  test "in a chord, only the notes that stay are tied":
    check bars("{ <c' e'>4 ~ <c' g'> }") ==
      @["C4/quarter~ +E4/quarter ~C4/quarter +G4/quarter"]

  test "the same key on the piano is the same note":
    check bars("{ cis'4 ~ des' }") == @["C#14/quarter~ ~D#-14/quarter"]

  test "in a chord with the same sound twice, no note is tied twice":
    # A note prefers one with its own name, but only if no note before it has taken that.
    check bars("{ <b aisis>4 ~ aisis }") == @["B3/quarter +A#23/quarter~ ~A#23/quarter"]
    check bars("{ b4 ~ <aisis b> }") == @["B3/quarter~ ~A#23/quarter +B3/quarter"]
    check bars("{ <b aisis>4 ~ ces' }") == @["B3/quarter~ +A#23/quarter ~C#-14/quarter"]
    check bars("{ <b aisis>4 ~ <ces' b> }") ==
      @["B3/quarter~ +A#23/quarter~ ~C#-14/quarter ~+B3/quarter"]

  test "a rest ends a tie, a clef or key does not":
    check bars("{ c'4 ~ r c' ~ s }") == @["C4/quarter r/quarter C4/quarter s/quarter"]
    check bars("{ c'2 ~ \\clef bass \\key d \\major c' }") == @["C4/half~ ~C4/half"]

suite "keys and clefs":
  test "a score starts in C major, 4/4 and the treble clef":
    check attributes("{ c'1 }", "key") == @["1: 0 major"]
    check attributes("{ c'1 }", "time") == @["1: 4 4"]
    check attributes("{ c'1 }", "clef") == @["1: G 2"]

  test "a change goes where it is written":
    check attributes("{ c'1 \\key bes \\major \\clef bass c' }", "attributes").len == 2
    check attributes("{ c'1 \\key bes \\major c' }", "key") ==
      @["1: 0 major", "2: -2 major"]
    check attributes("{ c'2 \\clef alto c' }", "clef") == @["1: G 2", "1: C 3"]

  test "of two keys in a row, the first counts":
    check attributes("{ \\key f \\major \\key g \\major c'1 }", "key") ==
      @["1: -1 major"]
    check attributes(
      "{ c'1 \\key f \\major \\key g \\major c' \\key d \\major c' }", "key"
    ) == @["1: 0 major", "2: -1 major", "3: 2 major"]

  test "of two time signatures or clefs in a row, the last counts":
    check attributes("{ \\time 3/4 \\time 2/4 c'2 }", "time") == @["1: 2 4"]
    check attributes("{ \\clef alto \\clef bass c'2 }", "clef") == @["1: F 4"]

  test "a change at the end is left out":
    check attributes("{ c'1 \\key d \\major }", "key") == @["1: 0 major"]

  test "the number of sharps depends on the tonic and mode":
    for (key, fifths) in {
      "c \\major": 0,
      "fis \\major": 6,
      "ces \\major": -7,
      "a \\minor": 0,
      "f \\minor": -4,
      "gis \\minor": 5,
      "c \\ionian": 0,
      "d \\dorian": 0,
      "e \\phrygian": 0,
      "f \\lydian": 0,
      "g \\mixolydian": 0,
      "a \\aeolian": 0,
      "b \\locrian": 0,
      "g \\dorian": -1,
    }:
      let mode = key.split('\\')[1]
      check attributes("{ \\key " & key & " c'1 }", "key") ==
        @["1: " & $fifths & " " & mode]

  test "clefs have a sign and a line":
    for (clef, expected) in {
      "treble": "G 2",
      "violin": "G 2",
      "G": "G 2",
      "G2": "G 2",
      "french": "G 1",
      "soprano": "C 1",
      "mezzosoprano": "C 2",
      "alto": "C 3",
      "C": "C 3",
      "tenor": "C 4",
      "baritone": "C 5",
      "varbaritone": "F 3",
      "baritonevarF": "F 3",
      "bass": "F 4",
      "F": "F 4",
      "subbass": "F 5",
    }:
      check attributes("{ \\clef \"" & clef & "\" c'1 }", "clef") == @["1: " & expected]

  test "a clef can be some octaves off":
    for (clef, expected) in {
      "treble_8": "G 2 -1",
      "treble^8": "G 2 1",
      "bass_15": "F 4 -2",
      "tenor^15": "C 4 2",
      "treble_(8)": "G 2 -1",
      "treble_[8]": "G 2 -1",
    }:
      check attributes("{ \\clef \"" & clef & "\" c'1 }", "clef") == @["1: " & expected]

  test "any other clef is an error":
    checkFails "{ c'1 \\clef percussion c' }",
      "bar 2: the clef percussion is not supported yet"
    checkFails "{ \\clef \"treble_3\" c' }",
      "bar 1: the clef treble_3 is not supported yet"

suite "repeats":
  # The bars are divided and numbered as in LilyPond 2.27.6.

  test "repeat signs stand at the edges of a bar":
    check measures("{ c'1 \\repeat volta 2 { d'1 e'1 } f'1 }") ==
      @["1: C4/whole", "2: |: D4/whole", "3: E4/whole :|", "4: F4/whole"]

  test "they are written as a barline with a style of its own":
    let score = convert("{ c'1 \\repeat volta 2 { \\key d \\major d'1 } }")
    check """
    <measure number="2">
      <barline location="left">
        <bar-style>heavy-light</bar-style>
        <repeat direction="forward" />
      </barline>
      <attributes>""" in
      score
    check """
      <barline location="right">
        <bar-style>light-heavy</bar-style>
        <repeat direction="backward" />
      </barline>
    </measure>""" in
      score

  test "at the beginning, there is no sign":
    check measures("{ \\repeat volta 2 { c'1 } }") == @["1: C4/whole :|"]
    check measures("{ \\partial 4 \\repeat volta 2 { c'4 d'1 } }") ==
      @["(0): C4/quarter", "1: D4/whole :|"]

  test "more than two times are written down":
    check measures("{ \\repeat volta 4 { c'1 } }") == @["1: C4/whole :|x4"]

  test "a repeat within a bar splits it":
    check measures("{ c'2 \\repeat volta 2 { d'2 e'2 } f'2 g'1 }") ==
      @[
        "1: C4/half", "(X1): |: D4/half", "2: E4/half :|", "(X2): F4/half",
        "3: G4/whole",
      ]
    check measures(
      "{ \\partial 4 \\repeat volta 2 { c'4 d'2. } \\repeat volta 2 { e'4 f'2. } }"
    ) == @["(0): C4/quarter", "1: D4/half. :|", "(X1): |: E4/quarter", "2: F4/half. :|"]

  test "the notes go on in the rest of a split bar":
    check measures("{ c'4 \\repeat volta 2 { d'1 } e'2. }") ==
      @["1: C4/quarter", "(X1): |: D4/half.~", "2: ~D4/quarter :|", "(X2): E4/half."]
    check measures("{ r2 \\repeat volta 2 { R2 R1 } }") ==
      @["1: r/half", "(X1): |: R/512", "2: R/1024 :|"]

  test "the pickup at the beginning can be split too":
    check measures("{ \\partial 2 c'4 \\repeat volta 2 { d'4 e'1 } }") ==
      @["(0): C4/quarter", "(X1): |: D4/quarter", "1: E4/whole :|"]

  test "\\partial counts after a repeat sign":
    check measures("{ \\repeat volta 2 { c'2 \\partial 4 } d'4 e'1 }") ==
      @["1: C4/half :|", "(X1): D4/quarter", "2: E4/whole"]

  test "a tie can go into a repeat":
    check measures("{ c'1 ~ \\repeat volta 2 { c'1 } }") ==
      @["1: C4/whole~", "2: |: ~C4/whole :|"]

  test "endings have brackets, and only the last one stays open":
    check measures("{ \\repeat volta 2 c'1 \\alternative { d' e' } f' }") ==
      @["1: C4/whole", "2: [1 D4/whole 1] :|", "3: [2 E4/whole 2]", "4: F4/whole"]
    let score = convert("{ \\repeat volta 2 c'1 \\alternative { d' e' } }")
    check parseXml(score).findAll("ending").mapIt(it.attr("type")) ==
      @["start", "stop", "start", "discontinue"]

  test "an ending can be for several times":
    check measures(
      "{ \\repeat volta 4 c'1 \\alternative { \\volta 1,3 d' \\volta 2 e' \\volta 4 f' } }"
    ) ==
      @[
        "1: C4/whole", "2: [1, 3 D4/whole 1, 3] :|x4", "3: [2 E4/whole 2] :|x4",
        "4: [4 F4/whole 4]",
      ]

  test "all endings begin at the same place in the bar":
    check measures(
      "{ \\repeat volta 2 { c'2. } \\alternative { { d'4 } { e'4 f'1 } } g'1 }"
    ) ==
      @[
        "1: C4/half.", "(X1): [1 D4/quarter 1] :|", "2: [2 E4/quarter",
        "3: F4/whole 2]", "4: G4/whole",
      ]
    # The bar number only goes up if the first ending completes its bar.
    check measures("{ \\repeat volta 2 { c'1 } \\alternative { { d'2 } { e'1 } } f'1 }") ==
      @["1: C4/whole", "2: [1 D4/half 1] :|", "(X1): [2 E4/whole 2]", "3: F4/whole"]
    check measures("{ \\repeat volta 2 c'2. \\alternative { d'8 e'4 } f'1 }") ==
      @[
        "1: C4/half.", "(X1): [1 D4/eighth 1] :|", "(X2): [2 E4/quarter 2]",
        "2: F4/whole",
      ]

  test "after an ending without notes, the music goes on where the endings began":
    check measures("{ \\repeat volta 2 { c'1 } \\alternative { d'2 { } } e'1 f'1 }") ==
      @["1: C4/whole", "2: [1 D4/half 1] :|", "(X1): E4/whole", "3: F4/whole"]
    check measures("{ \\repeat volta 2 { c'2. } \\alternative { d'4 { } } e'1 }") ==
      @["1: C4/half.", "(X1): [1 D4/quarter 1] :|", "2: E4/quarter~", "3: ~E4/half."]
    checkFails(
      "{ \\repeat volta 2 c'1 \\alternative { { \\time 3/4 d'2. } { } } e'2. }",
      "bar 3: a time signature in any ending but the last is not supported yet",
    )

  test "all endings can begin in the pickup, which does not count as a bar":
    check measures(
      "{ \\partial 2 \\repeat volta 2 { c'4 } \\alternative { d'4 e'4 } f'1 }"
    ) ==
      @[
        "(0): C4/quarter", "(X1): [1 D4/quarter 1] :|", "(X2): [2 E4/quarter 2]",
        "1: F4/whole",
      ]
    check measures(
      "{ \\partial 2 \\repeat volta 2 { c'4 } \\alternative { { d'4 a'1 } e'4 } f'1 }"
    ) ==
      @[
        "(0): C4/quarter", "(X1): [1 D4/quarter", "1: A4/whole 1] :|",
        "(X2): [2 E4/quarter 2]", "2: F4/whole",
      ]
    # The first ending does not complete bar 1, so that number is used again.
    check measures(
      "{ \\partial 2 \\repeat volta 2 { c'4 } \\alternative { d'2 e'4 } f'1 }"
    ) ==
      @[
        "(0): C4/quarter", "(X1): [1 D4/quarter~", "1: ~D4/quarter 1] :|",
        "(X2): [2 E4/quarter 2]", "1: F4/whole",
      ]
    # The second one does not even get to a bar, so it takes back none.
    check measures(
      "{ \\partial 2 \\repeat volta 3 c'4 \\alternative { { d'4 a'1 } e'8 g'4 } f'1 }"
    ) ==
      @[
        "(0): C4/quarter", "(X1): [1 D4/quarter", "1: A4/whole 1] :|x3",
        "(X2): [2 E4/eighth 2] :|x3", "(X3): [3 G4/quarter 3]", "2: F4/whole",
      ]

  test "\\partial before the endings is only for the first":
    check measures(
      "{ \\repeat volta 2 { c'1 \\partial 4 } \\alternative { d'4 e'4 } f'1 }"
    ) ==
      @[
        "1: C4/whole", "2: [1 D4/quarter 1] :|", "3: [2 E4/quarter 2]",
        "(X1): F4/half.~", "4: ~F4/quarter",
      ]

  test "a time signature may only change in the last ending":
    check measures(
      "{ \\repeat volta 2 c'1 \\alternative { d'1 { \\time 3/4 e'2. } } f'2. }"
    ) == @["1: C4/whole", "2: [1 D4/whole 1] :|", "3: [2 E4/half. 2]", "4: F4/half."]
    checkFails(
      "{ \\repeat volta 2 c'1 \\alternative { { \\time 3/4 d'2. } e'2. } }",
      "bar 3: a time signature in any ending but the last is not supported yet",
    )

  test "the rest of a split bar is still within that bar":
    checkFails(
      "{ \\repeat volta 2 { c'2 } \\time 3/4 d'2. }",
      "bar 1: a time signature within a bar is not supported yet",
    )
