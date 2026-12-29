## Reads one voice of music from LilyPond source text.

import std/[bitops, math, options, rationals, sequtils, sets, strutils, tables]
from std/unicode import runeLen
import ./[commands, lexer, music, notenames]

type
  Warning* = object ## Something in the source that was skipped.
    line*, col*: int ## Where it first appears.
    message*: string
    unsupported*: string
      ## What the notes or bars are wrong without, such as `\tuplet`. Empty if they are right.
    count*: int ## How often it appears.

  ParsedSource* = object
    music*: seq[Music] ## The pieces in the source, in order.
    warnings*: seq[Warning]

  Parser = object
    lexer: Lexer
    token: Token ## The next token to read.
    last: Token ## The token before it.
    duration: Duration ## The last duration, for notes that leave theirs out.
    durationLost: bool ## Whether the last duration was in a block we skipped.
    language: Language
    savedLanguages: seq[Language]
    variables: Table[string, Music]
    otherVariables: HashSet[string] ## Those that do not hold music.
    musicFunctions: HashSet[string] ## Those of them that can change the notes.
    warnings: OrderedTable[string, Warning] ## By message.
    trillHasPitch: bool ## Whether the next `\startTrillSpan` comes with a second pitch.

const
  MaxNumber = 1_000_000 # far more than music needs, and small enough to multiply safely
  Modes = [
    "major", "minor", "ionian", "dorian", "phrygian", "lydian", "mixolydian", "aeolian",
    "locrian",
  ]
  Rests = ["r", "R", "s"]
  ChordRepetition = "q"
  # `\include` with one of these does the same as `\language`.
  LanguageFiles = [
    "arabic.ly", "bagpipe.ly", "catalan.ly", "deutsch.ly", "english.ly", "espanol.ly",
    "español.ly", "français.ly", "italiano.ly", "makam.ly", "nederlands.ly",
    "norsk.ly", "persian.ly", "portugues.ly", "português.ly", "suomi.ly", "svenska.ly",
    "turkish-makam.ly", "vlaams.ly",
  ]
  # The first token of a mark on a note, such as `(`, `-.` or `^"text"`.
  Marks = {
    tkOpenParen, tkCloseParen, tkOpenBracket, tkCloseBracket, tkColon, tkDash, tkCaret,
    tkUnderscore,
  }
  Shorthands = {tkDot, tkDash, tkCloseAngle, tkCaret, tkPlus, tkUnderscore, tkBang}

func `$`*(warning: Warning): string =
  result = $warning.line & ":" & $warning.col & ": warning: " & warning.message
  if warning.count > 1:
    result.add " (" & $warning.count & " times)"

proc advance(parser: var Parser) =
  parser.last = move parser.token
  parser.token = parser.lexer.next()

proc fail(parser: Parser, message: string) {.noreturn.} =
  failAt(parser.token.line, parser.token.col, message)

proc failUnexpected(parser: Parser) {.noreturn.} =
  let token = parser.token
  if token.kind in {tkWord .. tkScheme}:
    parser.fail("unexpected " & $token.kind & " " & escape(token.text))
  else:
    parser.fail("unexpected " & $token.kind)

proc warnSkipped(parser: var Parser, token: Token, what: string, unsupported = "") =
  let warning = Warning(
    line: token.line,
    col: token.col,
    message: "skipped " & what,
    unsupported: unsupported,
  )
  inc parser.warnings.mgetOrPut(warning.message, warning).count

proc parseNumber(parser: var Parser): int =
  if parser.token.kind != tkInt:
    parser.failUnexpected()
  try:
    result = parseInt(parser.token.text)
  except ValueError:
    result = int.high
  if result > MaxNumber:
    parser.fail("the number is too large")
  parser.advance()

proc parseFraction(parser: var Parser): Rational[int] =
  ## Reads `2` or `2/3`.
  result = parser.parseNumber().toRational
  if parser.token.kind == tkSlash:
    parser.advance()
    let denominator = parser.token
    let den = parser.parseNumber()
    if den == 0:
      failAt(denominator.line, denominator.col, "cannot divide by zero")
    result = result / den

proc atDuration(parser: Parser): bool =
  parser.token.kind == tkInt or
    (parser.token.kind == tkCommand and "\\" & parser.token.text in LongNotes)

proc readDuration(parser: var Parser): Duration =
  let start = parser.token
  result = Duration(factor: 1 // 1)
  if start.kind == tkCommand:
    result.log = -1 - LongNotes.find("\\" & start.text)
    parser.advance()
  else:
    let number = parser.parseNumber()
    if not isPowerOfTwo(number):
      failAt(start.line, start.col, start.text & " is not a note length")
    result.log = fastLog2(number)
  while parser.token.kind == tkDot:
    inc result.dots
    parser.advance()
  while parser.token.kind == tkStar:
    parser.advance()
    let factor = result.factor * parser.parseFraction()
    if max(factor.num, factor.den) > MaxNumber:
      parser.fail("the duration is multiplied too often")
    result.factor = factor

proc parseDuration(parser: var Parser, note: Token): Duration =
  ## Reads the duration of `note`, or repeats the last one if it has none.
  if parser.atDuration:
    parser.duration = parser.readDuration()
    parser.durationLost = false
  elif parser.durationLost:
    failAt(
      note.line, note.col,
      "this note needs a duration, because the last duration is in a skipped block",
    )
  result = parser.duration

proc usedVariable(parser: Parser): string =
  ## The name of the variable that is used next, as `\name` or `$name`. Empty if there is none.
  let token = parser.token
  if token.kind == tkCommand and token.text in parser.variables:
    result = token.text
  elif token.kind == tkScheme and token.text[0] == '$' and
      token.text[1 ..^ 1] in parser.variables:
    result = token.text[1 ..^ 1]

proc atScheme(parser: Parser): bool =
  ## Whether a Scheme expression comes next that does not stand for music.
  parser.token.kind == tkScheme and parser.usedVariable == ""

proc atPitch(parser: Parser): bool =
  parser.token.kind == tkWord and findPitch(parser.language, parser.token.text).isSome

proc atNote(parser: Parser): bool =
  parser.atPitch or (
    parser.token.kind == tkWord and
    (parser.token.text in Rests or parser.token.text == ChordRepetition)
  )

proc parseOctave(parser: var Parser): int =
  while parser.token.kind in {tkQuote, tkComma}:
    result += (if parser.token.kind == tkQuote: 1 else: -1)
    parser.advance()

proc parsePitch(parser: var Parser): Pitch =
  if parser.token.kind != tkWord:
    parser.failUnexpected()
  let found = findPitch(parser.language, parser.token.text)
  if found.isNone:
    parser.fail("unknown note name " & escape(parser.token.text))
  result = found.get
  parser.advance()
  result.octave = parser.parseOctave()
  if parser.token.kind in {tkBang, tkQuestion}:
    parser.warnSkipped(parser.token, "cautionary accidental")
    while parser.token.kind in {tkBang, tkQuestion}:
      parser.advance()
  if parser.token.kind == tkEquals: # as in `c'='`
    parser.advance()
    result.octaveCheck = some parser.parseOctave()

proc parseNote(parser: var Parser): Music =
  let start = parser.token
  let pitches =
    if parser.atDuration:
      @[]
    else:
      @[parser.parsePitch()]
  result = Music(
    kind: mkNote, note: Note(pitches: pitches, duration: parser.parseDuration(start))
  )

proc parseRest(parser: var Parser): Music =
  let start = parser.token
  parser.advance()
  let kind = parseEnum[RestKind](start.text)
  result =
    Music(kind: mkRest, rest: Rest(kind: kind, duration: parser.parseDuration(start)))

proc parseKey(parser: var Parser): Music =
  let tonic = parser.parsePitch()
  if parser.token.kind != tkCommand or parser.token.text notin Modes:
    parser.fail("expected a mode such as \\major")
  result = Music(kind: mkKey, key: Key(tonic: tonic, mode: parser.token.text))
  parser.advance()

proc parseTime(parser: var Parser): Music =
  let beats = parser.parseNumber()
  if parser.token.kind != tkSlash:
    parser.failUnexpected()
  parser.advance()
  let start = parser.token
  let unit = parser.parseNumber()
  if unit == 0:
    failAt(start.line, start.col, "a time signature cannot end in zero")
  result = Music(kind: mkTime, time: TimeSignature(beats: beats, unit: unit))

proc parseClef(parser: var Parser): Music =
  if parser.token.kind notin {tkWord, tkString}:
    parser.failUnexpected()
  result = Music(kind: mkClef, clef: parser.token.text)
  parser.advance()

proc parseLanguage(parser: var Parser) =
  ## Reads the name after `\language`, or the file name of an `\include` that does the same.
  if parser.token.kind != tkString:
    parser.failUnexpected()
  var name = parser.token.text
  name.removeSuffix(".ly")
  try:
    parser.language = parseEnum[Language](name)
  except ValueError:
    parser.fail("note names in " & escape(name) & " are not supported")
  parser.advance()

proc skipBlock(parser: var Parser): seq[Token] {.discardable.} =
  ## Skips from an opening brace to the one that closes it. Returns all of it.
  let start = parser.token
  var depth = 0
  while true:
    case parser.token.kind
    of tkOpenBrace:
      inc depth
    of tkCloseBrace:
      dec depth
    of tkEof:
      failAt(start.line, start.col, "unclosed {")
    else:
      discard
    result.add parser.token
    parser.advance()
    if depth == 0:
      break

proc skipMarkupWord(parser: var Parser) =
  ## Skips a word of a text. The lexer splits up words such as `rit.`, but not at spaces.
  const Separate = {tkOpenBrace, tkCloseBrace, tkCommand, tkString, tkScheme, tkEof}
  let start = parser.token
  parser.advance()
  if start.kind notin Separate:
    while parser.token.kind notin Separate and parser.token.line == parser.last.line and
        parser.token.col == parser.last.col + parser.last.text.runeLen:
      parser.advance()

proc skipMarkup(parser: var Parser) =
  ## Skips a word, string or `{ }` block, or a command with its arguments.
  case parser.token.kind
  of tkOpenBrace:
    parser.skipBlock()
  of tkCloseBrace, tkEof:
    discard
  of tkCommand:
    let command = parser.token.text
    parser.advance()
    if command.isMarkupCommand:
      let (values, texts) = command.markupArguments
      for _ in 1 .. values:
        if parser.token.kind == tkOpenBrace:
          parser.skipBlock()
        elif parser.token.kind notin {tkCloseBrace, tkCommand, tkEof}:
          parser.skipMarkupWord()
      for _ in 1 .. texts:
        parser.skipMarkup()
    elif command notin parser.otherVariables:
      # Defined somewhere else. Only take what cannot be music.
      while parser.token.kind in {tkString, tkScheme}:
        parser.advance()
      if parser.token.kind == tkOpenBrace and parser.token.line == parser.last.line:
        parser.skipBlock()
  else:
    parser.skipMarkupWord()

proc skipMark(parser: var Parser, mark: Token) =
  ## Skips a mark on a note, such as `(`, `-.` or `^"text"`, of which `mark` is the first token and
  ## has been read already.
  case mark.kind
  of tkOpenParen:
    parser.warnSkipped(mark, "slur")
  of tkOpenBracket:
    parser.warnSkipped(mark, "beam")
  of tkColon:
    parser.warnSkipped(mark, "tremolo")
    if parser.token.kind == tkInt:
      parser.advance()
  of tkDash, tkCaret, tkUnderscore:
    # Before anything else, such as `^\markup` or `_(`, these only choose above or below.
    if parser.token.kind in Shorthands + {tkInt, tkString} or
        (parser.token.kind == tkWord and not parser.atNote):
      parser.warnSkipped(mark, "articulation, fingering or text")
      parser.advance()
  else: # the end of a slur or beam
    discard

proc skipNumber(parser: var Parser): bool {.discardable.} =
  ## Skips a number with all that belongs to it, as in `-1`, `4.`, `2/3`, `8*3` or `1,2`.
  if parser.token.kind == tkDash:
    let dash = parser.token
    parser.advance()
    if parser.token.kind notin {tkInt, tkReal}: # an articulation such as `-.`
      parser.skipMark(dash)
      return true
  result = parser.token.kind in {tkInt, tkReal}
  if result:
    parser.advance()
    while parser.token.kind in {tkDot, tkSlash, tkStar, tkComma}:
      parser.advance()
      if parser.last.kind != tkDot and parser.token.kind in {tkInt, tkReal}:
        parser.advance()

proc skipText(parser: var Parser): bool {.discardable.} =
  ## Skips a string, word, markup or Scheme expression.
  if parser.token.kind == tkString or parser.atScheme or
      (parser.token.kind == tkWord and not parser.atNote):
    parser.advance()
    result = true
  elif parser.token.kind == tkCommand and parser.token.text == "markup":
    parser.advance()
    parser.skipMarkup()
    result = true

proc skipKey(parser: var Parser) =
  ## Skips a name such as `color`, `Staff.Stem` or `#'color`.
  if parser.atScheme:
    parser.advance()
  elif parser.token.kind in {tkWord, tkString} and not parser.atNote:
    parser.advance()
    while parser.token.kind == tkDot:
      parser.advance()
      if parser.token.kind in {tkWord, tkString, tkInt, tkReal}:
        parser.advance()

proc skipArguments(parser: var Parser, command: Token)

proc skipAssigned(parser: var Parser) =
  ## Skips the value after an equals sign. That is never music.
  case parser.token.kind
  of tkInt, tkReal, tkDash:
    parser.skipNumber()
    if parser.token.kind == tkCommand and parser.token.text in ["cm", "mm", "in", "pt"]:
      parser.advance()
  of tkWord:
    parser.advance()
  of tkCommand:
    if not parser.skipText():
      let command = parser.token
      parser.advance()
      parser.skipArguments(command)
  else:
    parser.skipText()

proc skipArgument(parser: var Parser, argument: Argument) =
  ## Skips an argument if it is there. Anything else is left for the caller, who will complain if it
  ## makes no sense as music.
  case argument
  of argNumber:
    if parser.atScheme: # as in `\ottava #1`
      parser.advance()
    else:
      parser.skipNumber()
  of argText:
    parser.skipText()
  of argValue:
    if parser.token.kind == tkCommand and parser.token.text == "default":
      parser.advance()
    elif not parser.skipText():
      parser.skipNumber()
  of argKey:
    parser.skipKey()
  of argName:
    parser.skipKey()
    while parser.atScheme:
      parser.advance()
  of argAssigned:
    if parser.token.kind == tkEquals:
      parser.advance()
      parser.skipAssigned()
  of argMetronome:
    parser.skipNumber()
    if parser.token.kind == tkEquals:
      parser.advance()
      parser.skipNumber()
      if parser.token.kind == tkDash: # a range such as `60-72`
        parser.skipNumber()
  of argPitch:
    if parser.atPitch:
      discard parser.parsePitch()
  of argMusic:
    discard

proc skipArguments(parser: var Parser, command: Token) =
  if command.text.takesArguments:
    for argument in command.text.arguments:
      parser.skipArgument(argument)
  else:
    # On a later line this may be something else, such as the next assignment.
    while (parser.token.kind == tkString or parser.atScheme) and
        parser.token.line == command.line:
      parser.advance()

proc parseItem(parser: var Parser, items: var seq[Music])

proc atMark(parser: Parser): bool =
  ## Whether something comes next that belongs to the note before it.
  parser.token.kind in Marks + {tkTilde} or (
    parser.token.kind == tkCommand and (
      parser.token.text == "rest" or parser.token.text.isNoteMark or
      parser.token.text in parser.otherVariables
    )
  )

proc parseMusic(parser: var Parser, after: string): seq[Music] =
  ## Reads the music that has to follow `after`. Adds nothing if that is a block of lyrics or
  ## something else that is not written as notes.
  var goesOn = true
  while goesOn:
    if parser.token.kind in {tkCloseBrace, tkEof}:
      parser.fail("expected music after " & after)
    let start = parser.token
    parser.parseItem(result)
    goesOn =
      result.len == 0 and not (start.kind == tkCommand and start.text in OtherModes)
  # What follows a single note belongs to it, and not to the command before it.
  var isDirected = false
    # whether there is only a `-`, `^` or `_` so far, as in `^\markup`
  while parser.atMark or (isDirected and parser.token.kind in {tkCommand, tkScheme}):
    let mark = parser.token
    parser.parseItem(result)
    isDirected = mark.kind in {tkDash, tkCaret, tkUnderscore} and parser.last == mark

proc parseChord(parser: var Parser): Music =
  ## Reads a chord such as `<c e g>4`.
  let start = parser.token
  parser.advance()
  var pitches: seq[Pitch]
  while parser.token.kind != tkCloseAngle:
    let part = parser.token
    case part.kind
    of tkWord:
      pitches.add parser.parsePitch()
    of tkTilde:
      parser.fail("ties inside a chord are not supported yet")
    of tkEof:
      failAt(start.line, start.col, "unclosed <")
    else: # marks and tweaks are skipped as usual
      var others: seq[Music]
      parser.parseItem(others)
      if others.len > 0:
        failAt(part.line, part.col, "a chord can only hold pitches")
  parser.advance()
  if pitches.len > 0:
    let duration = parser.parseDuration(start)
    result = Music(kind: mkNote, note: Note(pitches: pitches, duration: duration))
  else:
    result = Music(kind: mkEmptyChord)
    if parser.atDuration: # only matters to the notes after it
      discard parser.parseDuration(start)

proc parseSequence(parser: var Parser): Music =
  let start = parser.token
  parser.advance()
  result = Music(kind: mkSequence)
  while parser.token.kind != tkCloseBrace:
    if parser.token.kind == tkEof:
      failAt(start.line, start.col, "unclosed {")
    parser.parseItem(result.items)
  parser.advance()

proc parseItems(parser: var Parser, command: string): seq[Music] =
  ## Reads the music of a command, without the braces around it.
  let music = parser.parseMusic("\\" & command)
  result =
    if music.len == 1 and music[0].kind == mkSequence:
      music[0].items
    else:
      music

proc parseBlock(parser: var Parser, kind: MusicKind, command: string): Music =
  ## Reads the reference pitch and music of a command such as `\relative`.
  result = Music(kind: kind)
  if command == "fixed" or (command == "relative" and parser.atPitch):
    result.reference = some parser.parsePitch()
  result.items = parser.parseItems(command)

proc parseLength(parser: var Parser): Duration =
  ## Reads a duration that has to be there and that later notes do not repeat.
  if not parser.atDuration:
    parser.failUnexpected()
  result = parser.readDuration()

proc parseContext(parser: var Parser, command: string): seq[Music] =
  ## Reads what follows `\new` or `\context`, as in `\new Staff = "up" { }`.
  if parser.token.kind != tkWord:
    parser.failUnexpected()
  parser.advance()
  if parser.token.kind == tkEquals:
    parser.advance()
    if parser.token.kind notin {tkWord, tkString}:
      parser.failUnexpected()
    parser.advance()
  result = parser.parseMusic("\\" & command)

proc parseNumbers(parser: var Parser): seq[int] =
  ## Reads a number, or several that are written in Scheme, as in `#2` or `#'(1 3)`.
  if parser.token.kind == tkScheme:
    let text = parser.token.text
    for word in text.strip(chars = {'#', '$', '\'', '(', ')'}).splitWhitespace:
      if not word.allCharsInSet(Digits) or word.len > 6:
        parser.fail("the Scheme expression " & escape(text) & " is not supported here")
      result.add parseInt(word)
    if result.len == 0:
      parser.fail("the Scheme expression " & escape(text) & " is not supported here")
    parser.advance()
  else:
    result.add parser.parseNumber()

proc parseRepeat(parser: var Parser, command: Token): seq[Music] =
  ## Reads a `\repeat` together with its `\alternative`, which may also stand outside of it.
  if parser.token.kind notin {tkWord, tkString}:
    parser.failUnexpected()
  let kind = parser.token.text
  if kind in ["volta", "unfold"]:
    parser.advance()
    var music = Music(kind: if kind == "volta": mkRepeat else: mkUnfold)
    music.count = parser.parseNumbers()[0]
    music.items = parser.parseItems("repeat")
    if parser.token.kind == tkCommand and parser.token.text == "alternative":
      parser.parseItem(music.items)
    result = @[music]
  else:
    let name = "\\repeat " & kind
    parser.warnSkipped(command, name, name)
    parser.skipArguments(command)

proc parseVolta(parser: var Parser): Music =
  ## Reads the numbers and the music of a `\volta`.
  result = Music(kind: mkVolta, passes: parser.parseNumbers())
  while parser.token.kind == tkComma:
    parser.advance()
    result.passes.add parser.parseNumber()
  result.items = parser.parseItems("volta")

func unfolded(items: seq[Music]): seq[Music] =
  ## The same music with all repeats written out.
  for item in items:
    var music = item
    if item.kind == mkRepeat:
      music = Music(kind: mkUnfold, count: item.count, items: item.items)
    if music.kind in Blocks:
      music.items = music.items.unfolded
    result.add music

proc parseUnfolded(parser: var Parser): seq[Music] =
  ## Reads what follows `\unfoldRepeats`. That may begin with the types of repeats that it is for,
  ## as in `\unfoldRepeats volta,tremolo { }`.
  var types = ""
  while parser.token.kind in {tkComma, tkDot} or parser.atScheme or
      (parser.token.kind == tkWord and not parser.atNote):
    types.add parser.token.text
    parser.advance()
  result = parser.parseMusic("\\unfoldRepeats")
  if types == "" or "volta" in types:
    result = result.unfolded

proc parseCommand(parser: var Parser, items: var seq[Music]) =
  let command = parser.token
  parser.advance()
  case command.text
  of "key":
    items.add parser.parseKey()
  of "time":
    items.add parser.parseTime()
  of "clef":
    items.add parser.parseClef()
  of "relative":
    items.add parser.parseBlock(mkRelative, command.text)
  of "absolute", "fixed":
    items.add parser.parseBlock(mkFixed, command.text)
  of "repeat":
    items.add parser.parseRepeat(command)
  of "unfoldRepeats":
    items.add parser.parseUnfolded()
  of "alternative":
    items.add parser.parseBlock(mkAlternative, command.text)
  of "volta":
    items.add parser.parseVolta()
  of "skip":
    items.add Music(
      kind: mkRest, rest: Rest(kind: rkSkip, duration: parser.parseLength())
    )
  of "partial":
    items.add Music(kind: mkPartial, partial: parser.parseLength())
  of "octaveCheck":
    items.add Music(kind: mkOctaveCheck, check: parser.parsePitch())
  of "rest":
    if items.len == 0 or items[^1].kind != mkNote or items[^1].note.pitches.len > 1:
      failAt(command.line, command.col, "\\rest has to follow a note")
    let note = items[^1].note
    var rest = Rest(kind: rkRest, duration: note.duration)
    if note.pitches.len > 0:
      rest.pitch = some note.pitches[0]
    items[^1] = Music(kind: mkRest, rest: rest)
  of "new", "context":
    items.add parser.parseContext(command.text)
  of "language":
    parser.parseLanguage()
  of "languageSaveAndChange":
    parser.savedLanguages.add parser.language
    parser.parseLanguage()
  of "languageRestore":
    if parser.savedLanguages.len == 0:
      failAt(command.line, command.col, "there is no language to restore")
    parser.language = parser.savedLanguages.pop
  of "set":
    parser.skipKey() # its last word is the property, as in `Timing.measureLength`
    let setting = "\\set " & parser.last.text
    if parser.last.text in BarProperties:
      parser.warnSkipped(command, setting, setting)
    else:
      parser.warnSkipped(command, "unknown command \\set")
    parser.skipArguments(command)
  of "markup", "markuplist":
    parser.skipMarkup()
  of "version":
    parser.skipArguments(command)
  of "book", "bookpart":
    if parser.token.kind != tkOpenBrace:
      parser.failUnexpected()
    items.add Music(kind: mkBook, items: parser.parseSequence().items)
  of "score":
    discard
  # the braces after it hold the music
  of Simultaneous:
    failAt(command.line, command.col, "simultaneous music is not supported yet")
  elif command.text in Settings:
    if parser.token.kind == tkOpenBrace:
      for token in parser.skipBlock():
        if command.text in ["layout", "with"] and token.kind == tkWord and
            token.text in BarProperties:
          let setting = "setting " & token.text & " in \\" & command.text
          parser.warnSkipped(token, setting, setting)
  elif command.text == "include" and parser.token.text in LanguageFiles:
    parser.parseLanguage()
  else:
    let name = "\\" & command.text
    let unsupported =
      if command.text in parser.musicFunctions:
        "the music function " & name
      elif command.text.changesMusic:
        name
      else:
        ""
    parser.warnSkipped(command, "unknown command " & name, unsupported)
    parser.skipArguments(command)
    if command.text == "pitchedTrill":
      parser.trillHasPitch = true
    elif command.text == "startTrillSpan" and parser.trillHasPitch:
      parser.trillHasPitch = false
      if parser.atPitch:
        discard parser.parseNote()
      elif parser.token.kind == tkOpenAngle:
        discard parser.parseChord()
    elif command.text in OtherModes and parser.token.kind == tkOpenBrace:
      if parser.skipBlock().anyIt(it.kind == tkInt):
        parser.durationLost = true

proc parseItem(parser: var Parser, items: var seq[Music]) =
  ## Reads the next piece of music and adds it to `items`. Not everything in a source is music, so
  ## this may add nothing.
  let variable = parser.usedVariable
  if variable != "":
    items.add parser.variables[variable]
    parser.advance()
  elif parser.atDuration:
    items.add parser.parseNote()
  else:
    case parser.token.kind
    of tkWord:
      if parser.token.text == ChordRepetition:
        parser.fail("repeating a chord with q is not supported yet")
      items.add(
        if parser.token.text in Rests:
          parser.parseRest()
        else:
          parser.parseNote()
      )
    of tkCommand:
      parser.parseCommand(items)
    of tkOpenBrace:
      items.add parser.parseSequence()
    of tkTilde:
      if items.len == 0 or items[^1].kind != mkNote:
        parser.fail("a tie has to follow a note")
      items[^1].note.tied = true
      parser.advance()
    of tkBar:
      parser.advance()
    of Marks:
      let mark = parser.token
      parser.advance()
      parser.skipMark(mark)
    of tkScheme:
      parser.warnSkipped(parser.token, "Scheme expression")
      parser.advance()
    of tkOpenAngle:
      items.add parser.parseChord()
    of tkOpenDoubleAngle:
      parser.fail("simultaneous music is not supported yet")
    else:
      parser.failUnexpected()

proc valueGoesOn(parser: Parser, skipped: Token): bool =
  ## Whether a value that begins with something we skipped is not complete yet.
  if skipped.kind != tkCommand or skipped.text in ["markup", "markuplist"] or
      parser.last.kind == tkCloseBrace or parser.token.kind == tkEof:
    result = false
  else:
    result = skipped.text.needsMusic or parser.token.line == parser.last.line

func returnsMusic(value: Token): bool =
  ## Whether a value is a Scheme function whose result can be music.
  value.kind == tkScheme and "define-event-function" notin value.text and (
    "define-music-function" in value.text or "define-scheme-function" in value.text or
    "#{" in value.text
  )

proc parseAssignment(parser: var Parser) =
  ## Reads `name = value`. Only music is kept.
  let name = parser.token.text
  parser.advance()
  if parser.token.kind != tkEquals:
    parser.fail("expected = after " & name)
  parser.advance()
  if parser.token.returnsMusic:
    parser.musicFunctions.incl name
  else:
    parser.musicFunctions.excl name
  var items: seq[Music]
  if parser.token.kind in {tkInt, tkReal, tkDash, tkString, tkScheme} or
      (parser.token.kind == tkWord and not parser.atNote):
    parser.skipAssigned()
  else:
    var goesOn = true
    while goesOn:
      let start = parser.token
      parser.parseItem(items)
      goesOn = items.len == 0 and parser.valueGoesOn(start)
  if items.len > 0:
    parser.variables[name] = items[0]
    parser.otherVariables.excl name
  else:
    parser.variables.del name
    parser.otherVariables.incl name

proc parse*(source: string): ParsedSource =
  ## Reads all music in `source`. Raises `SourceError` where it cannot make sense of it.
  var parser =
    Parser(lexer: initLexer(source), duration: Duration(log: 2, factor: 1 // 1))
  parser.advance()
  while parser.token.kind != tkEof:
    if parser.token.kind in {tkWord, tkString}:
      parser.parseAssignment()
    elif parser.token.kind == tkInt:
      parser.failUnexpected()
    else:
      parser.parseItem(result.music)
  for warning in parser.warnings.values:
    result.warnings.add warning
