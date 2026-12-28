## Splits LilyPond source text into tokens.
##
## The lexer knows nothing about music: `cis'4.` is a word, a quote, an integer and a dot.
## Which words are note names depends on `\language`, so that is left to the parser.
##
## Only LilyPond's note syntax is covered. Lyrics and markup follow other rules, and their text
## is split up as if it were notes.

import std/strutils

type
  TokenKind* = enum
    ## The string of a symbol's kind is also its spelling in the source.
    tkEof = "end of input"
    tkWord = "word"
    tkCommand = "command"
    tkInt = "integer"
    tkReal = "real"
    tkString = "string"
    # Double angles come first, so that they win over single ones.
    tkOpenDoubleAngle = "<<"
    tkCloseDoubleAngle = ">>"
    tkOpenAngle = "<"
    tkCloseAngle = ">"
    tkOpenBrace = "{"
    tkCloseBrace = "}"
    tkOpenParen = "("
    tkCloseParen = ")"
    tkOpenBracket = "["
    tkCloseBracket = "]"
    tkQuote = "'"
    tkComma = ","
    tkDot = "."
    tkTilde = "~"
    tkBar = "|"
    tkEquals = "="
    tkDash = "-"
    tkCaret = "^"
    tkUnderscore = "_"
    tkColon = ":"
    tkSlash = "/"
    tkStar = "*"
    tkPlus = "+"
    tkBang = "!"
    tkQuestion = "?"

  Token* = object
    kind*: TokenKind
    text*: string ## As in the source, but without a string's quotes or a command's backslash.
    line*, col*: int ## Where the token starts, counted from 1. Columns are characters, not bytes.

  Lexer* = object
    source: string
    pos: int
    line, col: int

  LexError* = object of ValueError
    ## Source text that cannot be split into tokens. The message starts with the position.
    line*, col*: int

const
  Symbols = tkOpenDoubleAngle..tkQuestion
  ByteOrderMark = "\xEF\xBB\xBF"
  WordLetters = Letters + {'\x80'..'\xFF'} # every byte of a non-ASCII character counts as a letter
  CommandSymbols = {'!', '(', ')', '<', '>', '[', ']', '\\', '-', '^', '~', '%', '*', '='}

proc fail(line, col: int, message: string) {.noinline, noreturn.} =
  let error = newException(LexError, $line & ":" & $col & ": " & message)
  error.line = line
  error.col = col
  raise error

proc initLexer*(source: string): Lexer =
  result = Lexer(source: source, line: 1, col: 1)
  if source.startsWith(ByteOrderMark):
    result.pos = ByteOrderMark.len

proc atEnd(lexer: Lexer): bool = lexer.pos >= lexer.source.len

proc lookingAt(lexer: Lexer, text: string): bool =
  lexer.source.continuesWith(text, lexer.pos)

proc peek(lexer: Lexer, offset = 0): char =
  ## The byte `offset` places ahead, or NUL past the end of the source.
  let pos = lexer.pos + offset
  if pos < lexer.source.len: lexer.source[pos] else: '\0'

proc advance(lexer: var Lexer, count = 1) =
  for _ in 1..count:
    let c = lexer.source[lexer.pos]
    inc lexer.pos
    if c == '\n':
      inc lexer.line
      lexer.col = 1
    elif c notin '\x80'..'\xBF': # the later bytes of a UTF-8 character
      inc lexer.col

proc skipBlockComment(lexer: var Lexer) =
  let (line, col) = (lexer.line, lexer.col)
  while not lexer.lookingAt("%}"):
    if lexer.atEnd:
      fail(line, col, "unclosed block comment")
    lexer.advance()
  lexer.advance(2)

proc skipBlanks(lexer: var Lexer) =
  ## Skips whitespace and comments.
  while true:
    if lexer.lookingAt("%{"):
      lexer.skipBlockComment()
    elif lexer.peek == '%':
      while not lexer.atEnd and lexer.peek != '\n':
        lexer.advance()
    elif lexer.peek in Whitespace:
      lexer.advance()
    else:
      break

proc readWord(lexer: var Lexer): string =
  let start = lexer.pos
  while lexer.peek in WordLetters or (lexer.peek in {'-', '_'} and lexer.peek(1) in WordLetters):
    lexer.advance()
  result = lexer.source[start..<lexer.pos]

proc readDigits(lexer: var Lexer): string =
  let start = lexer.pos
  while lexer.peek in Digits:
    lexer.advance()
  result = lexer.source[start..<lexer.pos]

proc readNumber(lexer: var Lexer): (TokenKind, string) =
  result = (tkInt, lexer.readDigits())
  if lexer.peek == '.' and lexer.peek(1) in Digits: # in `4.` the dot belongs to a duration
    lexer.advance()
    result = (tkReal, result[1] & "." & lexer.readDigits())

proc readString(lexer: var Lexer): string =
  let (line, col) = (lexer.line, lexer.col)
  lexer.advance()
  while lexer.peek != '"':
    if lexer.atEnd:
      fail(line, col, "unclosed string")
    var c = lexer.peek
    if c == '\\' and lexer.peek(1) in {'n', 't', '"', '\'', '\\'}:
      lexer.advance()
      c = case lexer.peek
        of 'n': '\n'
        of 't': '\t'
        else: lexer.peek
    result.add c
    lexer.advance()
  lexer.advance()

proc readCommand(lexer: var Lexer): string =
  let first = lexer.peek(1)
  if first notin WordLetters + Digits + CommandSymbols:
    fail(lexer.line, lexer.col, "expected a command after the backslash")
  lexer.advance()
  if first in WordLetters:
    result = lexer.readWord()
  elif first in Digits:
    result = lexer.readDigits()
  else:
    result = $first
    lexer.advance()

proc readSymbol(lexer: var Lexer): (TokenKind, string) =
  for kind in Symbols:
    if lexer.lookingAt($kind):
      lexer.advance(len($kind))
      return (kind, $kind)
  fail(lexer.line, lexer.col, "unexpected character " & escape($lexer.peek))

proc next*(lexer: var Lexer): Token =
  ## Returns the next token. At the end of the source that is `tkEof`, however often it is called.
  ## Raises `LexError` if the source cannot be read any further.
  lexer.skipBlanks()
  result = Token(kind: tkEof, line: lexer.line, col: lexer.col)
  if not lexer.atEnd:
    (result.kind, result.text) =
      case lexer.peek
      of WordLetters: (tkWord, lexer.readWord())
      of Digits: lexer.readNumber()
      of '"': (tkString, lexer.readString())
      of '\\': (tkCommand, lexer.readCommand())
      else: lexer.readSymbol()

proc tokenize*(source: string): seq[Token] =
  ## Returns every token in `source`, without the final `tkEof`.
  var lexer = initLexer(source)
  var token = lexer.next()
  while token.kind != tkEof:
    result.add token
    token = lexer.next()
