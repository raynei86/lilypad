## Note names, which spell a step and its accidental in one word.
##
## Quarter tones are not supported.

import std/[options, strutils]
import ./music

type Language* = enum
  ## Named as in `\language`.
  nederlands
  english
  deutsch

func englishAlter(suffix: string): Option[int] =
  case suffix
  of "", "-natural":
    some 0
  of "s", "-sharp":
    some 1
  of "ss", "x", "-sharpsharp":
    some 2
  of "f", "-flat":
    some -1
  of "ff", "-flatflat":
    some -2
  else:
    none int

func dutchAlter(step: Step, suffix: string): Option[int] =
  case suffix
  of "":
    some 0
  of "is":
    some 1
  of "isis":
    some 2
  of "es":
    some -1
  of "eses":
    some -2
  of "s":
    (if step in {stepE, stepA}: some -1 else: none int)
  of "ses":
    (if step in {stepE, stepA}: some -2 else: none int)
  else:
    none int

func germanAlter(step: Step, suffix: string): Option[int] =
  if step in {stepE, stepA} and suffix in ["es", "eses"]:
    # only `es` and `as`, not `ees`
    none int
  elif step == stepA and suffix == "sas":
    some -2
  elif step == stepB and suffix == "es": # that is `b`
    none int
  else:
    dutchAlter(step, suffix)

func findPitch*(language: Language, name: string): Option[Pitch] =
  ## The pitch that `name` stands for, without octave marks, or none if it is not a note name.
  if language == deutsch and name == "b":
    result = some Pitch(step: stepB, alter: -1)
  elif name.len > 0 and
      name[0] in (if language == deutsch: {'a', 'c' .. 'h'}
      else: {'a' .. 'g'}):
    let step =
      if name[0] == 'h':
        stepB
      else:
        parseEnum[Step](name[0 .. 0])
    let alter =
      case language
      of nederlands:
        dutchAlter(step, name[1 ..^ 1])
      of english:
        englishAlter(name[1 ..^ 1])
      of deutsch:
        germanAlter(step, name[1 ..^ 1])
    if alter.isSome:
      result = some Pitch(step: step, alter: alter.get)
