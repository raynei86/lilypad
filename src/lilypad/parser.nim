## Reads one voice of music from LilyPond source text.

import std/[math, options, rationals, strutils, tables]
import ./[lexer, music, notenames]

type
  ParsedSource* = object
    music*: seq[Music] ## The pieces in the source, in order.

  Parser = object
    lexer: Lexer
    token: Token ## The next token to read.
    duration: Duration ## The last duration, for notes that leave theirs out.
    language: Language
    variables: Table[string, Music]

const
  MaxNumber = 1_000_000 # far more than music needs, and small enough to multiply safely
  Modes = ["major", "minor", "ionian", "dorian", "phrygian", "lydian", "mixolydian", "aeolian",
    "locrian"]
  Rests = ["r", "R", "s"]

proc advance(parser: var Parser) =
  parser.token = parser.lexer.next()

proc fail(parser: Parser, message: string) {.noreturn.} =
  failAt(parser.token.line, parser.token.col, message)

proc failUnexpected(parser: Parser) {.noreturn.} =
  let token = parser.token
  if token.kind in {tkWord..tkScheme}:
    parser.fail("unexpected " & $token.kind & " " & escape(token.text))
  else:
    parser.fail("unexpected " & $token.kind)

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
  if parser.token.text == "0":
    parser.fail("a time signature cannot end in zero")
  result = Music(kind: mkTime, time: TimeSignature(beats: beats, unit: parser.parseNumber()))

proc parseClef(parser: var Parser): Music =
  if parser.token.kind notin {tkWord, tkString}:
    parser.failUnexpected()
  result = Music(kind: mkClef, clef: parser.token.text)
  parser.advance()

proc parseLanguage(parser: var Parser) =
  ## Reads the name from `\language "english"` or `\include "english.ly"`.
  if parser.token.kind != tkString:
    parser.failUnexpected()
  var name = parser.token.text
  name.removeSuffix(".ly")
  try:
    parser.language = parseEnum[Language](name)
  except ValueError:
    parser.fail("note names in " & escape(name) & " are not supported")
  parser.advance()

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
  if command.text in parser.variables:
    items.add parser.variables[command.text]
    return
  case command.text
  of "key": items.add parser.parseKey()
  of "time": items.add parser.parseTime()
  of "clef": items.add parser.parseClef()
  of "relative": items.add parser.parseRelative()
  of "new", "context": items.add parser.parseContext(command.text)
  of "score": discard # the braces after it hold the music
  of "language", "include": parser.parseLanguage()
  of "version": parser.advance()
  else: failAt(command.line, command.col, "unknown command \\" & command.text)

proc parseItem(parser: var Parser, items: var seq[Music]) =
  ## Reads the next piece of music and adds it to `items`. Not everything in a source is music, so
  ## this may add nothing.
  case parser.token.kind
  of tkWord:
    items.add(if parser.token.text in Rests: parser.parseRest() else: parser.parseNote())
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
  else:
    parser.failUnexpected()

proc skipNumber(parser: var Parser) =
  ## Skips a number with whatever belongs to it, as in `4.`, `3/4` or `1.5\cm`.
  while parser.token.kind in {tkInt, tkReal, tkDot, tkSlash}:
    parser.advance()
  if parser.token.kind == tkCommand and parser.token.text in ["cm", "mm", "in", "pt"]:
    parser.advance()

proc parseAssignment(parser: var Parser) =
  ## Reads `name = value`. Only music is kept.
  let name = parser.token.text
  parser.advance()
  if parser.token.kind != tkEquals:
    parser.fail("expected = after " & name)
  parser.advance()
  parser.variables.del name
  case parser.token.kind
  of tkDash:
    parser.advance()
    parser.skipNumber()
  of tkInt, tkReal:
    parser.skipNumber()
  of tkString, tkScheme:
    parser.advance()
  else:
    parser.variables[name] = parser.parseMusic(name & " =")

proc parse*(source: string): ParsedSource =
  ## Reads all music in `source`. Raises `SourceError` where it cannot make sense of it.
  var parser = Parser(lexer: initLexer(source), duration: Duration(base: 4, factor: 1 // 1))
  parser.advance()
  while parser.token.kind != tkEof:
    if parser.token.kind in {tkWord, tkString}:
      parser.parseAssignment()
    else:
      parser.parseItem(result.music)
