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
    text*: string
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

proc peek(lexer: Lexer): char =
  ## The next byte, or NUL at the end of the source.
  if lexer.atEnd: '\0' else: lexer.source[lexer.pos]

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

proc readSymbol(lexer: var Lexer): TokenKind =
  for kind in Symbols:
    if lexer.lookingAt($kind):
      lexer.advance(len($kind))
      return kind
  fail(lexer.line, lexer.col, "unexpected character " & escape($lexer.peek))

proc next*(lexer: var Lexer): Token =
  ## Returns the next token. At the end of the source that is `tkEof`, however often it is called.
  ## Raises `LexError` if the source cannot be read any further.
  lexer.skipBlanks()
  result = Token(kind: tkEof, line: lexer.line, col: lexer.col)
  if not lexer.atEnd:
    result.kind = lexer.readSymbol()
    result.text = $result.kind

proc tokenize*(source: string): seq[Token] =
  ## Returns every token in `source`, without the final `tkEof`.
  var lexer = initLexer(source)
  var token = lexer.next()
  while token.kind != tkEof:
    result.add token
    token = lexer.next()
