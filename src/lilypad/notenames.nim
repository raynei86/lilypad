## Note names, which spell a step and its accidental in one word.

import std/[options, strutils]
import ./music

func findPitch*(name: string): Option[Pitch] =
  ## The pitch that `name` stands for, without octave marks, or none if it is not a note name.
  if name.len > 0 and name[0] in 'a'..'g':
    let step = parseEnum[Step](name[0..0])
    case name[1..^1]
    of "": result = some Pitch(step: step)
    of "is": result = some Pitch(step: step, alter: 1)
    of "isis": result = some Pitch(step: step, alter: 2)
    of "es": result = some Pitch(step: step, alter: -1)
    of "eses": result = some Pitch(step: step, alter: -2)
    of "s":
      if step in {stepE, stepA}:
        result = some Pitch(step: step, alter: -1)
    of "ses":
      if step in {stepE, stepA}:
        result = some Pitch(step: step, alter: -2)
    else: discard
