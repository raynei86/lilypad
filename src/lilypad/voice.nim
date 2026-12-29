## Splits the music of a file into scores and works out the pitch of every note.
##
## A score is a flat list without blocks. Its octaves count from the C below middle C, as they do
## outside of `\relative` and `\fixed`, and every note has a pitch. Repeats are either written out
## or marked by signs.

import std/[algorithm, options, rationals, sequtils]
import ./music

type
  ExportError* = object of CatchableError ## Music that lilypad cannot convert.

  Octaves = object ## What the octave marks in a block count from.
    previous: Option[Pitch] ## The note before, inside `\relative` only.
    shift: int ## The octave of the reference pitch, inside `\fixed`.

  Ending = object
    passes: seq[int] ## The times that it is played.
    music: seq[Music]

func fail(message: string) {.noreturn.} =
  raise newException(ExportError, message)

func takesTime(music: seq[Music]): bool =
  music.anyIt(it.kind in {mkNote, mkRest})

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

func passes(alternative: Music, count: int): seq[seq[int]] =
  ## The times that each ending is played.
  let isNumbered = alternative.items.anyIt(it.kind == mkVolta)
  # Without `\volta`, the first ending is for all times that the others leave.
  let first = count - alternative.items.len + 1
  for i, ending in alternative.items:
    result.add(
      if ending.kind == mkVolta:
        ending.passes
      elif isNumbered:
        toSeq(1 .. count)
      elif i == 0:
        toSeq(1 .. first)
      else:
        @[first + i]
    )

func addWithSigns(
    score: var seq[Music], body: seq[Music], endings: seq[Ending], count: int
) =
  if not body.takesTime:
    fail("a \\repeat volta without notes is not supported yet")
  if (body & endings.mapIt(it.music).concat).anyIt(it.kind == mkRepeatStart):
    fail("a \\repeat volta inside of another one is not supported yet")
  # Music goes on after the last ending, so that one has to be for the last time.
  if endings.len > 0 and (
    endings.mapIt(it.passes).concat.sorted != toSeq(1 .. count) or
    count notin endings[^1].passes
  ):
    fail("the endings of \\repeat volta " & $count & " are not supported yet")

  score.add Music(kind: mkRepeatStart)
  score.add body

  # If the first endings have no notes, there is only a sign to go back that many times.
  var first = 0
  while first < endings.len and not endings[first].music.takesTime:
    score.add endings[first].music
    inc first
  let early = endings[0 ..< first].mapIt(it.passes).concat.sorted
  if early != toSeq(1 .. early.len):
    fail("the endings of \\repeat volta " & $count & " are not supported yet")
  if endings.len == 0:
    score.add Music(kind: mkRepeatEnd, times: count)
  elif first > 0:
    score.add Music(kind: mkRepeatEnd, times: min(early.len + 1, count))

  for i, ending in endings[first ..^ 1]:
    if ending.music.takesTime:
      score.add Music(kind: mkEndingStart, numbers: ending.passes)
      score.add ending.music
      score.add(
        if ending.passes == @[count]:
          Music(kind: mkEndingEnd)
        else:
          Music(kind: mkRepeatEnd, times: count)
      )
    else:
      # What follows the last ending still begins where all endings do.
      if first + i == endings.high:
        score.add Music(kind: mkEndingStart)
      score.add ending.music

func add(
  score: var seq[Music], items: seq[Music], octaves: var Octaves, last: var seq[Pitch]
)

func addRepeat(
    score: var seq[Music], repeat: Music, octaves: var Octaves, last: var seq[Pitch]
) =
  ## Adds a repeat to a score. Its music is only worked out once, because it has the same pitches
  ## each time.
  let count = max(repeat.count, 1)
  var items = repeat.items
  var alternative = Music(kind: mkAlternative)
  if items.len > 0 and items[^1].kind == mkAlternative:
    alternative = items.pop
  let passes = alternative.passes(count)
  if passes.anyIt(it.len == 0):
    fail(repeat.blockPrefix & "has " & $alternative.items.len & " endings")

  var body: seq[Music]
  body.add(items, octaves, last)
  var endings: seq[Ending]
  for i, item in alternative.items:
    let inside =
      if item.kind == mkVolta:
        item.items
      else:
        @[item]
    var ending = Ending(passes: passes[i])
    ending.music.add(inside, octaves, last)
    endings.add ending

  if repeat.kind == mkRepeat and count > 1:
    score.addWithSigns(body, endings, count)
  else:
    for pass in 1 .. count:
      score.add body
      for ending in endings:
        if pass in ending.passes:
          score.add ending.music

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
        fail(
          "there is no note before the duration " & $item.note.duration &
            " that it could repeat"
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
      fail("a \\book cannot be inside of other music")
    of mkRepeat, mkUnfold:
      score.addRepeat(item, octaves, last)
    of mkAlternative:
      fail("\\alternative is only supported at the end of a \\repeat")
    of mkVolta:
      fail("\\volta is only supported inside of \\alternative")
    of mkRepeatStart, mkRepeatEnd, mkEndingStart, mkEndingEnd:
      raiseAssert "the parser leaves these out"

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
      if score.takesTime:
        result.add score
