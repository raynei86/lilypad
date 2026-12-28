## Reads one voice of music from LilyPond source text.

import std/[math, options, rationals, strutils, tables]
import ./[lexer, music, notenames]

type
  Warning* = object
    ## Something in the source that was skipped.
    line*, col*: int ## Where it first appears.
    message*: string
    count*: int ## How often it appears.

  ParsedSource* = object
    music*: seq[Music] ## The pieces in the source, in order.
    warnings*: seq[Warning]

  Parser = object
    lexer: Lexer
    token: Token ## The next token to read.
    last: Token ## The token before it.
    duration: Duration ## The last duration, for notes that leave theirs out.
    language: Language
    variables: Table[string, Music]
    warnings: OrderedTable[string, Warning] ## By message.

const
  MaxNumber = 1_000_000 # far more than music needs, and small enough to multiply safely
  Modes = ["major", "minor", "ionian", "dorian", "phrygian", "lydian", "mixolydian", "aeolian",
    "locrian"]
  Rests = ["r", "R", "s"]
  # `\include` with one of these does the same as `\language`.
  LanguageFiles = ["catalan.ly", "deutsch.ly", "english.ly", "espanol.ly", "español.ly",
    "français.ly", "italiano.ly", "nederlands.ly", "norsk.ly", "portugues.ly", "português.ly",
    "suomi.ly", "svenska.ly", "vlaams.ly"]
  # Commands whose block says nothing about the notes.
  Settings = ["header", "layout", "midi", "paper", "with"]
  # Commands whose block is not written as notes.
  OtherModes = ["addlyrics", "chordmode", "chords", "drummode", "drums", "figuremode", "figures",
    "lyricmode", "lyrics", "lyricsto"]
  # Commands with words among their arguments. After any other command a word is a note, or a
  # mistake that should not go unnoticed.
  WordCommands = ["accidentalStyle", "change", "hide", "offset", "omit", "override", "repeat",
    "revert", "set", "shape", "tweak", "unset"]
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
  if token.kind in {tkWord..tkScheme}:
    parser.fail("unexpected " & $token.kind & " " & escape(token.text))
  else:
    parser.fail("unexpected " & $token.kind)

proc warnSkipped(parser: var Parser, token: Token, what: string) =
  let warning = Warning(line: token.line, col: token.col, message: "skipped " & what)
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

proc parseDuration(parser: var Parser): Duration =
  ## Reads a duration, or repeats the last one if there is none.
  if parser.token.kind == tkInt:
    let start = parser.token
    parser.duration = Duration(base: parser.parseNumber(), factor: 1 // 1)
    if not isPowerOfTwo(parser.duration.base):
      failAt(start.line, start.col, start.text & " is not a note length")
    while parser.token.kind == tkDot:
      inc parser.duration.dots
      parser.advance()
    while parser.token.kind == tkStar:
      parser.advance()
      let factor = parser.duration.factor * parser.parseFraction()
      if max(factor.num, factor.den) > MaxNumber:
        parser.fail("the duration is multiplied too often")
      parser.duration.factor = factor
  result = parser.duration

proc atPitch(parser: Parser): bool =
  parser.token.kind == tkWord and findPitch(parser.language, parser.token.text).isSome

proc atNote(parser: Parser): bool =
  parser.atPitch or (parser.token.kind == tkWord and parser.token.text in Rests)

proc parsePitch(parser: var Parser): Pitch =
  if parser.token.kind != tkWord:
    parser.failUnexpected()
  let found = findPitch(parser.language, parser.token.text)
  if found.isNone:
    parser.fail("unknown note name " & escape(parser.token.text))
  result = found.get
  parser.advance()
  while parser.token.kind in {tkQuote, tkComma}:
    result.octave += (if parser.token.kind == tkQuote: 1 else: -1)
    parser.advance()
  if parser.token.kind in {tkBang, tkQuestion}:
    parser.warnSkipped(parser.token, "cautionary accidental")
    parser.advance()

proc parseNote(parser: var Parser): Music =
  let pitch = parser.parsePitch()
  result = Music(kind: mkNote, note: Note(pitch: pitch, duration: parser.parseDuration()))

proc parseRest(parser: var Parser): Music =
  let kind = parseEnum[RestKind](parser.token.text)
  parser.advance()
  result = Music(kind: mkRest, rest: Rest(kind: kind, duration: parser.parseDuration()))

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

proc skipBlock(parser: var Parser) =
  ## Skips from an opening brace to the one that closes it.
  let start = parser.token
  var depth = 0
  while true:
    case parser.token.kind
    of tkOpenBrace: inc depth
    of tkCloseBrace: dec depth
    of tkEof: failAt(start.line, start.col, "unclosed {")
    else: discard
    parser.advance()
    if depth == 0:
      break

proc skipValue(parser: var Parser): bool =
  ## Skips the value after an equals sign, unless it is a command or music.
  if parser.token.kind == tkDash:
    parser.advance()
  case parser.token.kind
  of tkString, tkScheme:
    parser.advance()
    result = true
  of tkInt, tkReal: # may go on, as in `4.`, `3/4` or `1.5\cm`
    while parser.token.kind in {tkInt, tkReal, tkDot, tkSlash}:
      parser.advance()
    if parser.token.kind == tkCommand and parser.token.text in ["cm", "mm", "in", "pt"]:
      parser.advance()
    result = true
  else:
    result = false

proc skipArguments(parser: var Parser, command: Token) =
  ## Skips what looks like arguments of a command we do not know. They have to be on its line.
  let pitches = case command.text
    of "transpose": 2
    of "transposition", "octaveCheck": 1
    else: 0
  for _ in 1..pitches:
    discard parser.parsePitch()

  var kinds = {tkInt, tkReal, tkString, tkScheme, tkDot, tkSlash, tkStar}
  if command.text in WordCommands:
    kinds.incl tkWord
  while parser.token.kind in kinds and parser.token.line == command.line and not parser.atNote:
    if command.text in ["repeat", "tweak"] and parser.token.kind in {tkInt, tkScheme}:
      kinds.excl tkWord # the last argument, so the next word is a note
    parser.advance()
  if parser.token.kind == tkEquals:
    parser.advance()
    discard parser.skipValue()

proc skipMarkup(parser: var Parser) =
  ## Skips a `{ }` block, or a single text such as `\bold "Fine"`.
  while parser.token.kind in {tkCommand, tkScheme, tkInt, tkReal}:
    parser.advance()
  if parser.token.kind == tkOpenBrace:
    parser.skipBlock()
  elif parser.token.kind == tkString or (parser.token.kind == tkWord and not parser.atNote):
    parser.advance()

proc skipMark(parser: var Parser) =
  ## Skips a mark on a note, such as `(`, `-.` or `^"text"`.
  let mark = parser.token
  parser.advance()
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
    if parser.token.kind in Shorthands + {tkInt, tkString}:
      parser.warnSkipped(mark, "articulation, fingering or text")
      parser.advance()
  else: # the end of a slur or beam
    discard

proc parseItem(parser: var Parser, items: var seq[Music])

proc parseMusic(parser: var Parser, after: string): Music =
  ## Reads the music that has to follow `after`.
  var items: seq[Music]
  while items.len == 0:
    if parser.token.kind in {tkCloseBrace, tkEof}:
      parser.fail("expected music after " & after)
    parser.parseItem(items)
  result = items[0]

proc parseSequence(parser: var Parser): Music =
  let start = parser.token
  parser.advance()
  result = Music(kind: mkSequence)
  while parser.token.kind != tkCloseBrace:
    if parser.token.kind == tkEof:
      failAt(start.line, start.col, "unclosed {")
    parser.parseItem(result.items)
  parser.advance()

proc parseRelative(parser: var Parser): Music =
  result = Music(kind: mkRelative)
  if parser.atPitch:
    result.reference = some parser.parsePitch()
  let music = parser.parseMusic("\\relative")
  result.body = if music.kind == mkSequence: music.items else: @[music]

proc parseContext(parser: var Parser, command: string): Music =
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

proc parseCommand(parser: var Parser, items: var seq[Music]) =
  let command = parser.token
  parser.advance()
  case command.text
  of "key": items.add parser.parseKey()
  of "time": items.add parser.parseTime()
  of "clef": items.add parser.parseClef()
  of "relative": items.add parser.parseRelative()
  of "new", "context": items.add parser.parseContext(command.text)
  of "language": parser.parseLanguage()
  of "markup": parser.skipMarkup()
  of "version": parser.skipArguments(command)
  of "score": discard # the braces after it hold the music
  elif command.text in Settings:
    if parser.token.kind == tkOpenBrace:
      parser.skipBlock()
  elif command.text == "include" and parser.token.text in LanguageFiles:
    parser.parseLanguage()
  else:
    parser.warnSkipped(command, "unknown command \\" & command.text)
    parser.skipArguments(command)
    if command.text in OtherModes and parser.token.kind == tkOpenBrace:
      parser.skipBlock()

proc parseItem(parser: var Parser, items: var seq[Music]) =
  ## Reads the next piece of music and adds it to `items`. Not everything in a source is music, so
  ## this may add nothing.
  case parser.token.kind
  of tkWord:
    items.add(if parser.token.text in Rests: parser.parseRest() else: parser.parseNote())
  of tkCommand:
    if parser.token.text in parser.variables:
      items.add parser.variables[parser.token.text]
      parser.advance()
    else:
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
  of tkOpenParen, tkCloseParen, tkOpenBracket, tkCloseBracket, tkColon, tkDash, tkCaret,
      tkUnderscore:
    parser.skipMark()
  of tkScheme:
    parser.warnSkipped(parser.token, "Scheme expression")
    parser.advance()
  of tkOpenAngle:
    parser.fail("chords are not supported yet")
  of tkOpenDoubleAngle:
    parser.fail("simultaneous music is not supported yet")
  else:
    parser.failUnexpected()

proc valueGoesOn(parser: Parser): bool =
  ## Whether the next token still belongs to a value that has only had skipped commands so far.
  ## Without knowing those commands this is a guess: `mark = \fermata` is complete, while the music
  ## of `mel = \transpose c d` may be on the next line.
  if parser.token.kind == tkEof or parser.last.kind in {tkCloseBrace, tkString}:
    result = false
  else:
    result = parser.token.kind == tkOpenBrace or parser.token.line == parser.last.line

proc parseAssignment(parser: var Parser) =
  ## Reads `name = value`. Only music is kept.
  let name = parser.token.text
  parser.advance()
  if parser.token.kind != tkEquals:
    parser.fail("expected = after " & name)
  parser.advance()
  var items: seq[Music]
  if not parser.skipValue():
    parser.parseItem(items)
    while items.len == 0 and parser.valueGoesOn:
      parser.parseItem(items)
  if items.len > 0:
    parser.variables[name] = items[0]
  else:
    parser.variables.del name

proc parse*(source: string): ParsedSource =
  ## Reads all music in `source`. Raises `SourceError` where it cannot make sense of it.
  var parser = Parser(lexer: initLexer(source), duration: Duration(base: 4, factor: 1 // 1))
  parser.advance()
  while parser.token.kind != tkEof:
    if parser.token.kind in {tkWord, tkString}:
      parser.parseAssignment()
    else:
      parser.parseItem(result.music)
  for warning in parser.warnings.values:
    result.warnings.add warning
