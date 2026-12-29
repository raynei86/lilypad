## Splits the music of a file into scores and works out the pitch of every note.
##
## A score is a flat list without blocks. Its octaves count from the C below middle C, as they do
## outside of `\relative` and `\fixed`, and every note has a pitch.

import std/[options, rationals, sequtils]
import ./music

type
  ExportError* = object of CatchableError ## Music that lilypad cannot convert.

  Octaves = object ## What the octave marks in a block count from.
    previous: Option[Pitch] ## The note before, inside `\relative` only.
    shift: int ## The octave of the reference pitch, inside `\fixed`.

func resolve(octaves: var Octaves, pitch: Pitch): Pitch =
  ## The real pitch of the next note.
  result = pitch
  if octaves.previous.isSome:
    # As close as possible to the note before, which is up to three steps away.
    let previous = octaves.previous.get
    let steps = pitch.step.ord - previous.step.ord
    result.octave += previous.octave
    if steps > 3:
      dec result.octave
    elif steps < -3:
      inc result.octave
    result.octave = pitch.octaveCheck.get(result.octave)
    octaves.previous = some result
  else:
    result.octave += octaves.shift
  result.octaveCheck = none int

func correct(octaves: var Octaves, check: Pitch) =
  ## Moves the note before by as many octaves as an `\octaveCheck` is off.
  if octaves.previous.isSome:
    var previous = octaves.previous.get
    var found = octaves
    previous.octave +=
      check.octave - found.resolve(Pitch(step: check.step, alter: check.alter)).octave
    octaves.previous = some previous

func add(
    score: var seq[Music], items: seq[Music], octaves: var Octaves, last: var seq[Pitch]
) =
  ## Adds `items` to a score. `last` holds the pitches that a bare duration repeats.
  for item in items:
    case item.kind
    of mkNote:
      var music = item
      if item.note.pitches.len > 0:
        last = @[]
        for pitch in item.note.pitches:
          last.add octaves.resolve(pitch)
        if octaves.previous.isSome: # what follows a chord is close to its first note
          octaves.previous = some last[0]
      elif last.len == 0:
        raise newException(
          ExportError,
          "there is no note before the duration " & $item.note.duration &
            " that it could repeat",
        )
      music.note.pitches = last
      score.add music
    of mkEmptyChord:
      last = @[]
    of mkRest:
      var music = item
      if item.rest.pitch.isSome:
        music.rest.pitch = some octaves.resolve(item.rest.pitch.get)
      if item.rest.duration.factor != 0 // 1: # `s1*0` is only there to carry marks
        score.add music
    of mkKey, mkTime, mkPartial, mkClef:
      score.add item
    of mkOctaveCheck:
      octaves.correct(item.check)
    of mkSequence:
      score.add(item.items, octaves, last)
    of mkRelative:
      # Without a reference, the first note is as written. This F makes it so for all seven steps.
      var inner = Octaves(previous: some item.reference.get(Pitch(step: stepF)))
      score.add(item.items, inner, last)
    of mkFixed:
      var inner = Octaves(shift: item.reference.get(Pitch()).octave)
      score.add(item.items, inner, last)
    of mkBook:
      raise newException(ExportError, "a \\book cannot be inside of other music")
    of mkRepeat, mkUnfold, mkAlternative, mkVolta:
      raise newException(ExportError, item.blockPrefix & "is not supported yet")

func scores*(music: seq[Music]): seq[seq[Music]] =
  ## The scores in a file. Those without notes and rests are left out.
  for item in music:
    if item.kind == mkBook:
      result.add scores(item.items)
    else:
      var score: seq[Music]
      var octaves = Octaves()
      var last: seq[Pitch]
      score.add(@[item], octaves, last)
      if score.anyIt(it.kind in {mkNote, mkRest}):
        result.add score
