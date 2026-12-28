## Reads one voice of music from LilyPond source text.

import std/[math, options, rationals, strutils]
import ./[lexer, music, notenames]

type
  ParsedSource* = object
    music*: seq[Music] ## The pieces in the source, in order.

  Parser = object
    lexer: Lexer
    token: Token ## The next token to read.
    duration: Duration ## The last duration, for notes that leave theirs out.

const MaxNumber = 1_000_000 # far more than music needs, and small enough to multiply safely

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

proc parsePitch(parser: var Parser): Pitch =
  let found = findPitch(parser.token.text)
  if parser.token.kind != tkWord or found.isNone:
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

proc parseItem(parser: var Parser, items: var seq[Music])

proc parseSequence(parser: var Parser): Music =
  let start = parser.token
  parser.advance()
  result = Music(kind: mkSequence)
  while parser.token.kind != tkCloseBrace:
    if parser.token.kind == tkEof:
      failAt(start.line, start.col, "unclosed {")
    parser.parseItem(result.items)
  parser.advance()

proc parseItem(parser: var Parser, items: var seq[Music]) =
  ## Reads the next piece of music and adds it to `items`. Not everything in a source is music, so
  ## this may add nothing.
  case parser.token.kind
  of tkWord:
    items.add(if parser.token.text in ["r", "R", "s"]: parser.parseRest() else: parser.parseNote())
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

proc parse*(source: string): ParsedSource =
  ## Reads all music in `source`. Raises `SourceError` where it cannot make sense of it.
  var parser = Parser(lexer: initLexer(source), duration: Duration(base: 4, factor: 1 // 1))
  parser.advance()
  while parser.token.kind != tkEof:
    parser.parseItem(result.music)
