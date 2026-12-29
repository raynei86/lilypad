## Writes a score as MusicXML 4.0, with a single part and voice.
##
## LilyPond lets notes run over a barline, but in MusicXML each bar has to add up. So this divides
## the music into bars and splits notes where needed.
##
## A repeat sign has to stand at the edge of a measure too. Within a bar, it splits that bar into two
## measures, of which only the first one has the number of the bar.

import std/[bitops, rationals, sequtils, strutils, xmltree]
import ./[music, voice]

const
  Header =
    xmlHeader & """
<!DOCTYPE score-partwise PUBLIC "-//Recordare//DTD MusicXML 4.0 Partwise//EN" "http://www.musicxml.org/dtds/partwise.dtd">
"""
  # Lengths are counted in 1024th notes, the shortest that MusicXML has.
  WholeNote = 1024
  MaxDots = 10 # with more, a length cannot be a number of 1024th notes
  # Each is twice as long as the one before.
  NoteTypes = [
    "1024th", "512th", "256th", "128th", "64th", "32nd", "16th", "eighth", "quarter",
    "half", "whole", "breve", "long", "maxima",
  ]
  MiddleOctave = 4 ## Where MusicXML has `c'`.

type
  Attribute = enum ## In the order in which MusicXML wants them.
    atDivisions
    atKey
    atTime
    atClef

  Writer = object
    part: XmlNode
    measure: XmlNode ## The current measure, or nil before the first one.
    number: int ## The number of the current bar.
    left: int ## What is left of the measure.
    splits: int ## How many measures go on with a bar, so far.
    goesOn: bool ## Whether the next measure does so.
    rest: int ## The length of the next measure, or 0 for a full bar.
    pickup: int ## What `\partial` wants to be left at the next note, or 0.
    fullBar: int ## The length that the time signature asks for.
    barline: XmlNode ## The sign or bracket to write before the next note, or nil.
    attributes: array[Attribute, XmlNode] ## Changes to write before the next note.
    ending: string ## The numbers of the current ending, or empty.
    hasEndings: bool ## Whether the current repeat had an ending already.
    startsInPickup: bool ## Whether its endings begin in the pickup at the start.
    endingNumber: int ## The number of the bar before the current ending.
    endingRest, endingFullBar: int
      ## The `rest` and `fullBar` that all of them begin with.

  Head = object ## One of the notes in a chord.
    pitch: Pitch
    tiedBefore, tiedAfter: bool

func element(tag: string, children: varargs[XmlNode]): XmlNode =
  newXmlTree(tag, children)

func element(tag, text: string): XmlNode =
  newXmlTree(tag, [newText(text)])

func element(tag: string, number: int): XmlNode =
  element(tag, $number)

func withAttributes(
    node: XmlNode, attributes: varargs[tuple[key, val: string]]
): XmlNode =
  node.attrs = attributes.toXmlAttributes
  node

proc fail(writer: Writer, message: string) {.noreturn.} =
  let number =
    if writer.left > 0 or writer.goesOn:
      writer.number
    else:
      writer.number + 1
  raise newException(ExportError, "bar " & $number & ": " & message)

proc length(writer: Writer, duration: Duration): int =
  var length = 0 // 1
  if duration.dots <= MaxDots:
    let undotted =
      if duration.log < 0:
        (1 shl -duration.log) // 1
      else:
        1 // (1 shl duration.log)
    # Each dot adds half of what the one before it did.
    let dotted = ((2 shl duration.dots) - 1) // (1 shl duration.dots)
    length = undotted * dotted * duration.factor * WholeNote
  if length.den != 1 or length.num == 0:
    writer.fail("the length " & $duration & " is not supported yet")
  result = length.num

iterator noteLengths(length: int): tuple[noteType: string, dots, length: int] =
  ## The notes that add up to a length, starting with the longest.
  var left = length
  while left > 0:
    let longest = min(fastLog2(left), NoteTypes.high)
    var note = (noteType: NoteTypes[longest], dots: 0, length: 1 shl longest)
    var dot = note.length div 2
    while dot > 0 and left - note.length >= dot:
      note.length += dot
      inc note.dots
      dot = dot div 2
    yield note
    left -= note.length

proc startMeasure(writer: var Writer) =
  writer.measure = element("measure")
  if writer.goesOn:
    inc writer.splits
    writer.measure.attrs =
      {"number": "X" & $writer.splits, "implicit": "yes"}.toXmlAttributes
  else:
    inc writer.number
    writer.measure.attrs = {"number": $writer.number}.toXmlAttributes
  writer.part.add writer.measure
  writer.left = if writer.rest > 0: writer.rest else: writer.fullBar
  writer.rest = 0
  writer.goesOn = false

proc endMeasure(writer: var Writer) =
  ## Ends the current measure here. If the bar is not over, the next one goes on with it.
  if writer.left > 0:
    writer.rest = writer.left
    writer.left = 0
    writer.goesOn = true

proc startPickup(writer: var Writer) =
  ## Ends the current bar after `\partial`, or makes the next one that long.
  let isFirst = writer.measure.isNil
  if writer.left == 0:
    writer.startMeasure()
  writer.left = writer.pickup
  writer.pickup = 0
  if isFirst:
    writer.number = 0
    writer.measure.attrs = {"number": "0", "implicit": "yes"}.toXmlAttributes

proc writeChanges(writer: var Writer) =
  if not writer.barline.isNil:
    writer.measure.add writer.barline
    writer.barline = nil
  let changes = element("attributes")
  for change in writer.attributes.mitems:
    if not change.isNil:
      changes.add change
      change = nil
  if changes.len > 0:
    writer.measure.add changes

iterator measures(
    writer: var Writer, duration: Duration
): tuple[length: int, full: bool] =
  ## Goes on for a duration and gives the part of it in each measure, and whether that is all there
  ## is in the measure.
  var left = writer.length(duration)
  while left > 0:
    if writer.pickup > 0:
      writer.startPickup()
    elif writer.left == 0:
      writer.startMeasure()
    let length = min(left, writer.left)
    let full = writer.measure.len == 0 and length == writer.left
    writer.writeChanges()
    yield (length, full)
    writer.left -= length
    left -= length

proc addNote(writer: var Writer, heads: seq[Head], duration: Duration) =
  var left = writer.length(duration)
  var isFirst = true
  for (inMeasure, _) in writer.measures(duration):
    for (noteType, dots, length) in noteLengths(inMeasure):
      left -= length
      for i, head in heads:
        let octave = head.pitch.octave + MiddleOctave - 1
        if octave notin 0 .. 9:
          writer.fail("MusicXML has no octave for the note " & $head.pitch)
        let note = element("note")
        if i > 0:
          note.add element("chord")
        let pitch = element("pitch", element("step", toUpperAscii($head.pitch.step)))
        if head.pitch.alter != 0:
          pitch.add element("alter", head.pitch.alter)
        pitch.add element("octave", octave)
        note.add pitch
        note.add element("duration", length)
        # `tie` is for the sound and `tied` for the looks.
        var ties: seq[string]
        if head.tiedBefore or not isFirst:
          ties.add "stop"
        if head.tiedAfter or left > 0:
          ties.add "start"
        for tie in ties:
          note.add element("tie").withAttributes({"type": tie})
        note.add element("type", noteType)
        for _ in 1 .. dots:
          note.add element("dot")
        if ties.len > 0:
          note.add element(
            "notations", ties.mapIt(element("tied").withAttributes({"type": it}))
          )
        writer.measure.add note
      isFirst = false

proc addRest(writer: var Writer, rest: Rest) =
  for (inMeasure, full) in writer.measures(rest.duration):
    if full and rest.kind == rkFullMeasure:
      writer.measure.add element(
        "note",
        element("rest").withAttributes({"measure": "yes"}),
        element("duration", inMeasure),
      )
    else:
      for (noteType, dots, length) in noteLengths(inMeasure):
        let note = element(
          "note",
          element("rest"),
          element("duration", length),
          element("type", noteType),
        )
        for _ in 1 .. dots:
          note.add element("dot")
        if rest.kind in {rkSpacer, rkSkip}:
          note.attrs = {"print-object": "no"}.toXmlAttributes
        writer.measure.add note

proc setKey(writer: var Writer, key: Key) =
  # Counted in fifths from C major, where each one adds a sharp or takes away a flat.
  let step =
    case key.tonic.step
    of stepF: -1
    of stepC: 0
    of stepG: 1
    of stepD: 2
    of stepA: 3
    of stepE: 4
    of stepB: 5
  let mode =
    case key.mode
    of "lydian": 1
    of "mixolydian": -1
    of "dorian": -2
    of "minor", "aeolian": -3
    of "phrygian": -4
    of "locrian": -5
    else: 0
  writer.attributes[atKey] = element(
    "key",
    element("fifths", step + 7 * key.tonic.alter + mode),
    element("mode", key.mode),
  )

proc setTime(writer: var Writer, time: TimeSignature) =
  # In LilyPond, only the pickup at the start keeps its length.
  if writer.left + writer.rest > 0 and writer.number > 0:
    writer.fail("a time signature within a bar is not supported yet")
  let length = WholeNote * time.beats
  if length == 0 or length mod time.unit != 0:
    writer.fail(
      "the time signature " & $time.beats & "/" & $time.unit & " is not supported yet"
    )
  writer.fullBar = length div time.unit
  writer.attributes[atTime] =
    element("time", element("beats", time.beats), element("beat-type", time.unit))

proc setClef(writer: var Writer, name: string) =
  ## Takes names such as `bass` or, for one octave lower, `bass_8`.
  let base = name.split({'_', '^'})[0]
  let (sign, line) =
    case base
    of "treble", "violin", "G", "G2":
      ("G", 2)
    of "french":
      ("G", 1)
    of "soprano":
      ("C", 1)
    of "mezzosoprano":
      ("C", 2)
    of "alto", "C":
      ("C", 3)
    of "tenor":
      ("C", 4)
    of "baritone":
      ("C", 5)
    of "varbaritone", "baritonevarF":
      ("F", 3)
    of "bass", "F":
      ("F", 4)
    of "subbass":
      ("F", 5)
    else:
      ("", 0)
  let octaves =
    # The number may be in brackets, which only changes how it looks.
    case name[base.len ..^ 1].multiReplace(("(", ""), (")", ""), ("[", ""), ("]", ""))
    of "": 0
    of "_8": -1
    of "^8": 1
    of "_15": -2
    of "^15": 2
    else: int.high
  if sign == "" or octaves == int.high:
    writer.fail("the clef " & name & " is not supported yet")
  let clef = element("clef", element("sign", sign), element("line", line))
  if octaves != 0:
    clef.add element("clef-octave-change", octaves)
  writer.attributes[atClef] = clef

proc barline(location: string, children: varargs[XmlNode]): XmlNode =
  element("barline", children).withAttributes({"location": location})

proc bracket(writer: Writer, kind: string): XmlNode =
  ## The bracket over the current ending.
  element("ending").withAttributes({"number": writer.ending, "type": kind})

proc startRepeat(writer: var Writer) =
  writer.endMeasure()
  writer.hasEndings = false
  if not writer.measure.isNil: # at the beginning, there is no need for a sign
    writer.barline = barline(
      "left",
      element("bar-style", "heavy-light"),
      element("repeat").withAttributes({"direction": "forward"}),
    )

proc endRepeat(writer: var Writer, times: int) =
  let barline = barline("right", element("bar-style", "light-heavy"))
  if writer.ending != "":
    barline.add writer.bracket("stop")
    writer.ending = ""
  var sign = @{"direction": "backward"}
  if times != 2:
    sign.add ("times", $times)
  barline.add element("repeat").withAttributes(sign)
  writer.measure.add barline
  writer.endMeasure()

proc startEnding(writer: var Writer, numbers: seq[int]) =
  ## In LilyPond, all endings begin at the same place in the bar and with the same time signature.
  writer.endMeasure()
  if not writer.hasEndings:
    writer.hasEndings = true
    writer.endingRest = writer.rest
    writer.endingFullBar = writer.fullBar
    writer.startsInPickup = writer.goesOn and writer.number == 0
  elif writer.fullBar != writer.endingFullBar:
    writer.fail("a time signature in any ending but the last is not supported yet")
  elif writer.startsInPickup:
    # The pickup comes again, and after it the bar that the ending before did not complete.
    if writer.goesOn and writer.number > writer.endingNumber:
      dec writer.number
    writer.goesOn = true
  writer.rest = writer.endingRest
  writer.endingNumber = writer.number
  if numbers.len > 0:
    writer.ending = numbers.join(", ")
    writer.barline = barline("left", writer.bracket("start"))

proc endEnding(writer: var Writer) =
  ## Ends the last ending, whose bracket stays open.
  writer.measure.add barline("right", writer.bracket("discontinue"))
  writer.ending = ""
  writer.endMeasure()

func semitones(pitch: Pitch): int =
  const Steps: array[Step, int] = [0, 2, 4, 5, 7, 9, 11]
  12 * pitch.octave + Steps[pitch.step] + pitch.alter

func ties(note, next: Note): seq[tuple[start, stop: int]] =
  ## Which pitches of a note or chord are tied to which of the next one. Like LilyPond, this goes
  ## through the next pitches in order, and gives each one that has the same name or, if there is
  ## none, the same sound. No pitch is tied twice.
  if note.tied:
    for stop, pitch in next.pitches:
      var same, similar: seq[int]
      for start, other in note.pitches:
        if other.semitones == pitch.semitones and not result.anyIt(it.start == start):
          if other == pitch:
            same.add start
          else:
            similar.add start
      let starts = same & similar
      if starts.len > 0:
        result.add (starts[0], stop)

func noteAfter(score: seq[Music], index: int): Note =
  ## The next note or chord. Has no pitches if a rest or nothing follows.
  for i in index + 1 ..< score.len:
    case score[i].kind
    of mkNote:
      return score[i].note
    of mkRest:
      return Note()
    else:
      discard

proc toMusicXml*(score: seq[Music]): string =
  ## Converts one of the `scores` in a file. Raises `ExportError` if it contains something that is
  ## not supported yet.
  var writer = Writer(part: element("part").withAttributes({"id": "P1"}))
  writer.attributes[atDivisions] = element("divisions", WholeNote div 4)
  # LilyPond begins with these unless the score says otherwise.
  writer.setKey(Key(tonic: Pitch(step: stepC), mode: "major"))
  writer.setTime(TimeSignature(beats: 4, unit: 4))
  writer.setClef("treble")

  # Of several keys or pickups in a row, LilyPond only takes the first.
  var hasNewKey = false
  var before = Note()
  for i, item in score:
    case item.kind
    of mkNote:
      var heads = item.note.pitches.mapIt(Head(pitch: it))
      for tie in before.ties(item.note):
        heads[tie.stop].tiedBefore = true
      for tie in item.note.ties(score.noteAfter(i)):
        heads[tie.start].tiedAfter = true
      writer.addNote(heads, item.note.duration)
      before = item.note
      hasNewKey = false
    of mkRest:
      writer.addRest(item.rest)
      before = Note()
      hasNewKey = false
    of mkPartial:
      if writer.pickup == 0:
        writer.pickup = writer.length(item.partial)
    of mkKey:
      if not hasNewKey:
        writer.setKey(item.key)
        hasNewKey = true
    of mkTime:
      writer.setTime(item.time)
    of mkClef:
      writer.setClef(item.clef)
    of mkRepeatStart:
      writer.startRepeat()
    of mkRepeatEnd:
      writer.endRepeat(item.times)
    of mkEndingStart:
      writer.startEnding(item.numbers)
    of mkEndingEnd:
      writer.endEnding()
    of mkEmptyChord, mkOctaveCheck, Blocks:
      raiseAssert "`scores` leaves these out"

  let parts = element("score-part", element("part-name")).withAttributes({"id": "P1"})
  let document = element("score-partwise", element("part-list", parts), writer.part)
  result = Header & $document.withAttributes({"version": "4.0"}) & "\n"
