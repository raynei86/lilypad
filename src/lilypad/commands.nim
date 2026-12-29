## What the parser has to know about the commands it skips.
##
## Whatever follows the arguments of a command is music, so the parser must know where they end. The
## arguments listed here are those of LilyPond 2.27.6.

import std/[strutils, tables]

type Argument* = enum
  argNumber
    ## A number or duration, or a list of them: `-1`, `#1`, `4.`, `2/3`, `8*3` or `1,2`.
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
      "harmonicByRatio incipit invertChords magnifyMusic raiseNote scaleDurations times voices":
      @[argNumber, argMusic],
    "phrasingSlurDashPattern slurDashPattern tieDashPattern": @[argNumber, argNumber],
    "= barNumberCheck bendAfter codaMark magnifyStaff musicLength ottava segnoMark":
      @[argNumber],
    "finger mark rightHandFinger": @[argValue],
    "jump sectionLabel stanza tempoMark textEndMark textMark": @[argText],
    "tempo": @[argText, argMetronome],
    "inversion modalInversion modalTranspose transpose": @[argPitch, argPitch, argMusic],
    "autoChange": @[argPitch, argMusic],
    "resetRelativeOctave transposition": @[argPitch],
    "cueDuring": @[argText, argValue, argMusic],
    "cueDuringWithClef": @[argText, argValue, argText, argMusic],
    "quoteDuring": @[argText, argMusic],
    "transposedCueDuring": @[argText, argValue, argPitch, argMusic],
    "acciaccatura appoggiatura articulate compressMMRests crossStaff grace once " &
      "retrograde single slashedGrace temporary undo unfolded unfoldRepeats":
      @[argMusic],
  }

  # How many values, such as numbers, and how many texts the markup commands take.
  MarkupTable = {
    "coda doubleflat doublesharp draw-hline eyeglasses fermata flat natural null segno " &
      "semiflat semisharp sesquiflat sesquisharp sharp strut text-common-time text-cut-time " &
      "text-doubleflat text-doublesharp text-flat text-natural text-sharp varcoda":
      (0, 0),
    "annotate-moving bold box bracket caps center-align center-column circle column " &
      "column-lines concat dir-column dynamic ellipse figured-bass fill-line finger " &
      "first-visible fontCaps hbracket huge italic justified-lines justify justify-line large " &
      "larger left-align left-column line normal-size-sub normal-size-super normal-text " &
      "normal-weight normalsize number oval overlay overtie parenthesize right-align " &
      "right-column rounded-box sans serif small smallCaps smaller sub super teeny tie tiny " &
      "transparent typewriter underline undertie upright vcenter volta-number whiteout " &
      "with-true-dimensions wordwrap wordwrap-lines": (0, 1),
    "auto-footnote combine footnote fraction with-dimensions-from with-outline": (0, 2),
    "abs-hspace abs-vspace accidental backslashed-digit bar-line char compound-meter " &
      "draw-dashed-line draw-dotted-line draw-line fret-diagram fret-diagram-terse " &
      "fret-diagram-verbose fromproperty harp-pedal hspace justify-field justify-string " &
      "left-brace lookup markalphabet markletter multi-measure-rest-by-number musicglyph " &
      "polygon postscript property-recursive rest rhythm right-brace score simple slashed-digit " &
      "text-accidental tied-lyric triangle verbatim-file vspace wordwrap-field wordwrap-string":
      (1, 0),
    "abs-fontsize conditional-trill-markup font-select fontsize halign hcenter-in if " &
      "keep-with-tag lower magnify on-the-fly override override-lines pad-around pad-markup " &
      "pad-x pad-x-left pad-x-right page-link raise remove-with-tag replace rotate scale table " &
      "tag translate translate-scaled unless with-color with-link with-string-transformer " &
      "with-true-dimension with-url": (1, 1),
    "append-to-tag page-ref push-to-tag replace-with-tag with-dimension-from": (1, 2),
    "customTabClef note path qr-code rest-by-number woodwind-diagram": (2, 0),
    "general-align pad-to-box with-dimension with-dimensions": (2, 1),
    "put-adjacent": (2, 2),
    "fill-with-pattern": (2, 3),
    "arrow-head beam draw-circle draw-squiggle-line epsfile filled-box image note-by-number":
      (3, 0),
    "pattern": (3, 1),
    "align-on-other": (3, 2),
  }

  # Commands whose block says nothing about the notes.
  Settings* = ["header", "layout", "midi", "paper", "with"]
  # Commands that do the same as `<< >>`.
  Simultaneous* =
    ["partCombine", "partCombineDown", "partCombineUp", "partcombine", "simultaneous"]
  # Commands whose block is not written as notes.
  OtherModes* = [
    "addlyrics", "chordmode", "chords", "drummode", "drums", "figuremode", "figures",
    "lyricmode", "lyrics", "lyricsto",
  ]

  # Commands that change the pitches, the lengths or barlines, and which notes are played. LilyPond
  # has others that can do so, but only in rare cases.
  MusicChanges = splitWhitespace(
    "dropNote harmonicByFret harmonicByRatio inversion invertChords modalInversion " &
      "modalTranspose raiseNote reduceChords resetRelativeOctave retrograde transpose " &
      "cadenzaOn compoundMeter featherDurations measure measureRemainder polymetric premeasure " &
      "scaleDurations senzaMisura setMeasureLengthFromHere shiftDurations timeAbbrev times tuplet " &
      "acciaccatura addQuote afterGrace appendToTag applyMusic appoggiatura chordmode " &
      "drummode drums grace incipit include keepWithTag musicMap parallelMusic pushToTag " &
      "removeWithTag replaceWithTag slashedGrace unfolded void"
  )

  # Commands that stand for a mark on the note before them.
  NoteMarks = splitWhitespace(
    "! ( ) - < > ^ = accent accentus arpeggio bachschleifer bendAfter breakDynamicSpan " &
      "chordSlur circulus coda cr cresc dashBang dashDash dashDot dashHat dashLarger dashPlus " &
      "dashUnderscore decr decresc dim downbow downmordent downprall endcr endcresc enddecr " &
      "enddecresc enddim episemFinis episemInitium espressivo f fermata ff fff ffff fffff " &
      "finger flageolet fp fz glide glissando halfopen harmonic haydnturn heel heelcircle " &
      "henzelongfermata henzeshortfermata ictus laissezVibrer lheel lheeltoe lineprall " &
      "longfermata ltoe ltoeheel marcato mf mordent mp n noBeam nonArpeggiato open p portato " &
      "pp ppp pppp ppppp prall pralldown prallmordent prallprall prallup repeatTie " &
      "reverseturn rfz rheel rheeltoe rightHandFinger rtoe rtoeheel segno semicirculus sf sff " &
      "sfp sfz shortfermata signumcongruentiae slashturn snappizzicato sostenutoOff " &
      "sostenutoOn sp spp staccatissimo staccato startGraceSlur startGroup startTextSpan " &
      "startTrillSpan stopGraceSlur stopGroup stopTextSpan stopTrillSpan stopped sustainOff " &
      "sustainOn tenuto thumb toe treCorde trill turn unaCorda upbow upmordent upprall " &
      "varcoda varheel vartoe verylongfermata veryshortfermata vowelTransition"
  )

  # Properties that change the barlines when they are set.
  BarProperties* = ["measureLength", "measurePosition", "timing"]

  Arguments = block:
    var table: Table[string, seq[Argument]]
    for (names, arguments) in ArgumentTable:
      for name in names.splitWhitespace:
        table[name] = arguments
    table

  MarkupArguments = block:
    var table: Table[string, (int, int)]
    for (names, counts) in MarkupTable:
      for name in names.splitWhitespace:
        table[name] = counts
    table

func takesArguments*(command: string): bool =
  ## Whether the arguments of a command are known. All others take strings and Scheme at most.
  command in Arguments

func arguments*(command: string): seq[Argument] =
  Arguments.getOrDefault(command)

func needsMusic*(command: string): bool =
  argMusic in command.arguments

func isMarkupCommand*(command: string): bool =
  command in MarkupArguments

func markupArguments*(command: string): tuple[values, texts: int] =
  MarkupArguments.getOrDefault(command)

func isNoteMark*(command: string): bool =
  command in NoteMarks

func changesMusic*(command: string): bool =
  ## Whether the notes or bars are wrong once this command is skipped.
  command in MusicChanges
