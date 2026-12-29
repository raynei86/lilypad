## The music in a score, as the parser reads it.
##
## Everything stays as written. Octaves in particular are not worked out: inside `\relative` they
## depend on the notes before, and for a variable also on where it is used. The same goes for the
## pitch of a bare duration. The `voice` module works them out, using the same types.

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
    octaveCheck*: Option[int]
      ## In `c='`, the octave that the note should end up in. Matters only in `\relative`.

  Duration* = object
    log*: int
      ## 0 for a whole note, 1 for a half, 2 for a quarter; -1 to -3 for `\breve`,
      ## `\longa` and `\maxima`.
    dots*: int
    factor*: Rational[int] ## What the length is multiplied by, as in `R1*4`. Usually 1.

  Note* = object
    pitches*: seq[Pitch]
      ## Several for a chord. Empty for a bare duration, which repeats the note
      ## or chord before it.
    duration*: Duration
    tied*: bool ## Tied to the next note.

  RestKind* = enum
    rkRest = "r"
    rkFullMeasure = "R"
    rkSpacer = "s"
    rkSkip = "\\skip "

  Rest* = object
    kind*: RestKind
    duration*: Duration
    pitch*: Option[Pitch]
      ## Where a rest such as `b'4\rest` stands. Counts for the next octave in `\relative`.

  Key* = object
    tonic*: Pitch
    mode*: string ## `major`, `minor` or a church mode.

  TimeSignature* = object
    beats*, unit*: int ## 3 and 4 for `\time 3/4`.

  MusicKind* = enum
    mkNote
    mkEmptyChord
    mkRest
    mkKey
    mkTime
    mkPartial
    mkClef
    mkOctaveCheck
    mkSequence
    mkRelative
    mkFixed
    mkBook
    mkRepeat ## With repeat signs, from `\repeat volta`.
    mkUnfold
    mkAlternative
    mkVolta
    # The `voice` module turns repeats into these.
    mkRepeatStart
    mkRepeatEnd
    mkEndingStart
    mkEndingEnd ## Only for an ending without a repeat sign after it.

  Music* = object
    case kind*: MusicKind
    of mkNote:
      note*: Note
    of mkEmptyChord: ## `<>`, which takes no time and is only there to carry marks.
      discard
    of mkRest:
      rest*: Rest
    of mkKey:
      key*: Key
    of mkTime:
      time*: TimeSignature
    of mkPartial:
      partial*: Duration ## What is left of the current bar, usually for a pickup.
    of mkClef:
      clef*: string
    of mkOctaveCheck:
      check*: Pitch ## In `\octaveCheck c'`, what a note without marks should be here.
    of mkSequence, mkRelative, mkFixed, mkBook, mkRepeat, mkUnfold, mkAlternative,
        mkVolta:
      # a fixed block without a reference is `\absolute`
      reference*: Option[Pitch] ## The `c''` in `\relative c'' { }`.
      count*: int ## How often a repeat is played.
      passes*: seq[int] ## The times that `\volta 1,3` is for.
      items*: seq[Music]
        ## In a book, each of these is a score of its own, and in an `\alternative` an ending.
        ## A repeat has its `\alternative` in here too.
    of mkRepeatStart, mkEndingEnd:
      discard
    of mkRepeatEnd:
      times*: int ## How often the music before it is played.
    of mkEndingStart:
      numbers*: seq[int]
        ## What stands in its bracket. Empty if it has no notes, and then no bracket either.

const
  Blocks* = {
    mkSequence, mkRelative, mkFixed, mkBook, mkRepeat, mkUnfold, mkAlternative, mkVolta
  }
  LongNotes* = ["\\breve", "\\longa", "\\maxima"] ## For the logarithms -1, -2 and -3.

func `$`*(pitch: Pitch): string =
  ## The pitch in LilyPond's default note names.
  func marks(octave: int): string =
    (if octave < 0: "," else: "'").repeat(abs(octave))

  let accidental = if pitch.alter < 0: "es" else: "is"
  result = $pitch.step & accidental.repeat(abs(pitch.alter)) & marks(pitch.octave)
  if pitch.octaveCheck.isSome:
    result.add "=" & marks(pitch.octaveCheck.get)

func `$`*(duration: Duration): string =
  result =
    if duration.log < 0:
      LongNotes[-duration.log - 1]
    else:
      $(1 shl duration.log)
  result.add ".".repeat(duration.dots)
  if duration.factor != 1 // 1:
    result.add "*" & $duration.factor.num
    if duration.factor.den != 1:
      result.add "/" & $duration.factor.den

func blockPrefix*(music: Music): string =
  ## What stands before the opening brace of a block.
  case music.kind
  of mkRelative:
    result = "\\relative "
  of mkFixed:
    result = if music.reference.isSome: "\\fixed " else: "\\absolute "
  of mkBook:
    result = "\\book "
  of mkRepeat:
    result = "\\repeat volta " & $music.count & " "
  of mkUnfold:
    result = "\\repeat unfold " & $music.count & " "
  of mkAlternative:
    result = "\\alternative "
  of mkVolta:
    result = "\\volta " & music.passes.join(",") & " "
  else:
    result = ""
  if music.kind in Blocks and music.reference.isSome:
    result.add $music.reference.get & " "

func `$`*(music: Music): string =
  ## The music in LilyPond syntax, with every duration written out. Only repeat signs and endings
  ## have a notation of their own, such as `|: c'1 [1 d'1 :| [2 e'1 ]`.
  case music.kind
  of mkNote:
    result = music.note.pitches.join(" ")
    if music.note.pitches.len > 1:
      result = "<" & result & ">"
    result.add $music.note.duration
    if music.note.tied:
      result.add " ~"
  of mkEmptyChord:
    result = "<>"
  of mkRest:
    result =
      if music.rest.pitch.isSome:
        $music.rest.pitch.get & $music.rest.duration & "\\rest"
      else:
        $music.rest.kind & $music.rest.duration
  of mkKey:
    result = "\\key " & $music.key.tonic & " \\" & music.key.mode
  of mkTime:
    result = "\\time " & $music.time.beats & "/" & $music.time.unit
  of mkPartial:
    result = "\\partial " & $music.partial
  of mkClef:
    result = "\\clef \"" & music.clef & "\""
  of mkOctaveCheck:
    result = "\\octaveCheck " & $music.check
  of mkRepeatStart:
    result = "|:"
  of mkRepeatEnd:
    result =
      if music.times == 2:
        ":|"
      else:
        ":|x" & $music.times
  of mkEndingStart:
    result = "[" & music.numbers.join(",")
  of mkEndingEnd:
    result = "]"
  of Blocks:
    result = music.blockPrefix & "{ "
    for item in music.items:
      result.add $item & " "
    result.add "}"
