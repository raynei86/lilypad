## The music in a score, as the parser reads it.
##
## Everything stays as written. Octaves in particular are not worked out: inside `\relative` they
## depend on the notes before, and for a variable also on where it is used.

import std/[options, rationals, strutils]

type
  Step* = enum
    stepC = "c"
    stepD = "d"
    stepE = "e"
    stepF = "f"
    stepG = "g"
    stepA = "a"
    stepB = "b"

  Pitch* = object
    step*: Step
    alter*: int ## In semitones: 1 for a sharp, -1 for a flat.
    octave*: int ## Octave marks: 1 for each `'`, -1 for each `,`.

  Duration* = object
    base*: int ## 1 for a whole note, 4 for a quarter note and so on.
    dots*: int
    factor*: Rational[int] ## What the length is multiplied by, as in `R1*4`. Usually 1.

  Note* = object
    pitch*: Pitch
    duration*: Duration
    tied*: bool ## Tied to the next note.

  RestKind* = enum
    rkRest = "r"
    rkFullMeasure = "R"
    rkSpacer = "s"

  Rest* = object
    kind*: RestKind
    duration*: Duration

  Key* = object
    tonic*: Pitch
    mode*: string ## `major`, `minor` or a church mode.

  TimeSignature* = object
    beats*, unit*: int ## 3 and 4 for `\time 3/4`.

  MusicKind* = enum
    mkNote, mkRest, mkKey, mkTime, mkClef, mkSequence, mkRelative

  Music* = object
    case kind*: MusicKind
    of mkNote:
      note*: Note
    of mkRest:
      rest*: Rest
    of mkKey:
      key*: Key
    of mkTime:
      time*: TimeSignature
    of mkClef:
      clef*: string
    of mkSequence:
      items*: seq[Music]
    of mkRelative:
      reference*: Option[Pitch] ## The `c''` in `\relative c'' { }`.
      body*: seq[Music]

func `$`*(pitch: Pitch): string =
  ## The pitch in LilyPond's default note names.
  let accidental = if pitch.alter < 0: "es" else: "is"
  let mark = if pitch.octave < 0: "," else: "'"
  $pitch.step & accidental.repeat(abs(pitch.alter)) & mark.repeat(abs(pitch.octave))

func `$`*(duration: Duration): string =
  result = $duration.base & ".".repeat(duration.dots)
  if duration.factor != 1 // 1:
    result.add "*" & $duration.factor.num
    if duration.factor.den != 1:
      result.add "/" & $duration.factor.den

func `$`*(music: Music): string

func bracedList(items: seq[Music]): string =
  result = "{ "
  for item in items:
    result.add $item & " "
  result.add "}"

func `$`*(music: Music): string =
  ## The music in LilyPond syntax, with every duration written out.
  case music.kind
  of mkNote:
    result = $music.note.pitch & $music.note.duration & (if music.note.tied: " ~" else: "")
  of mkRest:
    result = $music.rest.kind & $music.rest.duration
  of mkKey:
    result = "\\key " & $music.key.tonic & " \\" & music.key.mode
  of mkTime:
    result = "\\time " & $music.time.beats & "/" & $music.time.unit
  of mkClef:
    result = "\\clef \"" & music.clef & "\""
  of mkSequence:
    result = bracedList(music.items)
  of mkRelative:
    result = "\\relative "
    if music.reference.isSome:
      result.add $music.reference.get & " "
    result.add bracedList(music.body)
