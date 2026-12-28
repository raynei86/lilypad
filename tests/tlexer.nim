import unittest2
import lilypad/lexer

proc texts(source: string): seq[string] =
  for token in tokenize(source):
    result.add token.text

proc kinds(source: string): seq[TokenKind] =
  for token in tokenize(source):
    result.add token.kind

proc positions(source: string): seq[(int, int)] =
  for token in tokenize(source):
    result.add (token.line, token.col)

template checkFails(source: string, atLine, atCol: int) =
  try:
    discard tokenize(source)
    checkpoint "no LexError for: " & source
    fail()
  except LexError as e:
    check (e.line, e.col) == (atLine, atCol)

suite "symbols":
  test "each symbol is its own token":
    check texts("{}()[]',.~|=-^_:/*+!?") == @["{", "}", "(", ")", "[", "]", "'", ",", ".", "~",
      "|", "=", "-", "^", "_", ":", "/", "*", "+", "!", "?"]

  test "a symbol has its own kind":
    check kinds("{ << < ' ?") == @[tkOpenBrace, tkOpenDoubleAngle, tkOpenAngle, tkQuote, tkQuestion]

  test "double angles win over single ones":
    check texts("<<<>>>") == @["<<", "<", ">>", ">"]

  test "an unknown character is an error":
    checkFails("{ &", 1, 3)

  test "a NUL byte is an error, not the end of input":
    checkFails("{\0}", 1, 2)

suite "whitespace and comments":
  test "empty and blank sources have no tokens":
    check tokenize("").len == 0
    check tokenize(" \t\r\n ").len == 0

  test "a line comment ends at the newline":
    check texts("{ % } (\n)") == @["{", ")"]

  test "a line comment may end the source":
    check texts("{ % }") == @["{"]

  test "a block comment can span lines":
    check texts("{ %{ ( \n ) %} }") == @["{", "}"]

  test "block comments do not nest":
    check texts("%{ %{ %} { %} }") == @["{"]

  test "an unclosed block comment is reported where it opens":
    checkFails("{\n  %{ }", 2, 3)

suite "positions":
  test "lines and columns count from one":
    check positions("{ (\n  )\r\n}") == @[(1, 1), (1, 3), (2, 3), (3, 1)]

  test "a block comment moves the position along":
    check positions("%{\n%} {") == @[(2, 4)]

  test "a non-ASCII character is one column":
    check positions("%{ é %} {") == @[(1, 9)]

  test "a leading byte order mark is skipped":
    check positions("\xEF\xBB\xBF{") == @[(1, 1)]

suite "pulling tokens":
  test "next returns one token at a time, then end of input for good":
    var lexer = initLexer("{ }")
    check lexer.next().kind == tkOpenBrace
    check lexer.next().kind == tkCloseBrace
    check lexer.next().kind == tkEof
    check lexer.next().kind == tkEof
