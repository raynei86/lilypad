## What the parser has to know about the commands it skips.
##
## Whatever follows the arguments of a command is music, so the parser must know where they end. The
## arguments listed here are those of LilyPond 2.27.6.

import std/[strutils, tables]

type
  Argument* = enum
    argNumber ## A number or duration, or a list of them: `-1`, `#1`, `4.`, `2/3`, `8*3` or `1,2`.
    argText ## A string, word, markup or Scheme expression.
    argValue ## Any text or number.
    argKey ## A name such as `color`, `Staff.Stem` or `#'color`.
    argName ## A key that may go on in Scheme, as in `Stem #'length`.
    argAssigned ## An equals sign with a value.
    argMetronome ## `4 = 60`
    argPitch
    argMusic ## Not skipped. Listed because the command is not complete without it.

const
  ArgumentTable = {
    "accidentalStyle hide label omit parenthesize popContextProperty propertyRevert " &
      "propertyUnset pushContextProperty revert unset": @[argName],
    "change override set": @[argName, argAssigned],
    "overrideProperty propertyOverride propertySet": @[argName, argValue],
    "propertyTweak tweak": @[argKey, argValue, argMusic],
    "alterBroken offset": @[argKey, argValue, argKey],
    "shape vshape": @[argValue, argKey],
    "applyOutput": @[argKey, argValue],
    "keepWithTag removeWithTag tag": @[argKey, argMusic],
    "repeat": @[argKey, argNumber, argMusic],
    "tuplet": @[argNumber, argNumber, argMusic],
    "shiftDurations": @[argNumber, argNumber, argMusic],
    "* % after afterGrace bendStartLevel dropNote featherDurations harmonicByFret " &
      "harmonicByRatio incipit invertChords magnifyMusic raiseNote scaleDurations times voices " &
      "volta": @[argNumber, argMusic],
    "phrasingSlurDashPattern slurDashPattern tieDashPattern": @[argNumber, argNumber],
    "= barNumberCheck bendAfter codaMark magnifyStaff musicLength ottava partial segnoMark " &
      "skip": @[argNumber],
    "finger mark rightHandFinger": @[argValue],
    "jump sectionLabel stanza tempoMark textEndMark textMark": @[argText],
    "tempo": @[argText, argMetronome],
    "inversion modalInversion modalTranspose transpose": @[argPitch, argPitch, argMusic],
    "autoChange": @[argPitch, argMusic],
    "octaveCheck resetRelativeOctave transposition": @[argPitch],
    "cueDuring": @[argText, argValue, argMusic],
    "cueDuringWithClef": @[argText, argValue, argText, argMusic],
    "quoteDuring": @[argText, argMusic],
    "transposedCueDuring": @[argText, argValue, argPitch, argMusic],
    "acciaccatura alternative appoggiatura articulate compressMMRests crossStaff grace once " &
      "partCombine partcombine retrograde single slashedGrace temporary undo unfolded " &
      "unfoldRepeats": @[argMusic]}

  # Commands whose block says nothing about the notes.
  Settings* = ["header", "layout", "midi", "paper", "with"]
  # Commands whose block is not written as notes.
  OtherModes* = ["addlyrics", "chordmode", "chords", "drummode", "drums", "figuremode", "figures",
    "lyricmode", "lyrics", "lyricsto"]

  Arguments = block:
    var table: Table[string, seq[Argument]]
    for (names, arguments) in ArgumentTable:
      for name in names.splitWhitespace:
        table[name] = arguments
    table

func takesArguments*(command: string): bool =
  ## Whether the arguments of a command are known. All others take strings and Scheme at most.
  command in Arguments

func arguments*(command: string): seq[Argument] =
  Arguments.getOrDefault(command)

func needsMusic*(command: string): bool =
  argMusic in command.arguments
