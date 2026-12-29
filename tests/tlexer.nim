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
    checkpoint "no SourceError for: " & source
    fail()
  except SourceError as e:
    check (e.line, e.col) == (atLine, atCol)

suite "symbols":
  test "each symbol is its own token":
    check texts("{}()[]',.~|=-^_:/*+!?") ==
      @[
        "{", "}", "(", ")", "[", "]", "'", ",", ".", "~", "|", "=", "-", "^", "_", ":",
        "/", "*", "+", "!", "?",
      ]

  test "a symbol has its own kind":
    check kinds("{ << < ' ?") ==
      @[tkOpenBrace, tkOpenDoubleAngle, tkOpenAngle, tkQuote, tkQuestion]

  test "double angles win over single ones":
    check texts("<<<>>>") == @["<<", "<", ">>", ">"]

  test "an unknown character is an error":
    checkFails("{ &", 1, 3)

  test "a NUL byte is an error, not the end of input":
    checkFails("{\0}", 1, 2)

suite "words and commands":
  test "a word may contain non-ASCII letters":
    check kinds("cis été") == @[tkWord, tkWord]
    check texts("cis été") == @["cis", "été"]

  test "a dash or underscore joins two letters into one word":
    check texts("c-sharp foo_bar") == @["c-sharp", "foo_bar"]

  test "a dash or underscore elsewhere is a symbol":
    check texts("c-. c_( c--") == @["c", "-", ".", "c", "_", "(", "c", "-", "-"]

  test "a word ends at a digit":
    check kinds("foo1") == @[tkWord, tkInt]

  test "a command's text has no backslash":
    check kinds("\\relative \\foo-bar") == @[tkCommand, tkCommand]
    check texts("\\relative \\foo-bar") == @["relative", "foo-bar"]

  test "a command may be a number":
    check kinds("\\12") == @[tkCommand]
    check texts("\\12") == @["12"]

  test "a command may be a single symbol":
    check kinds("\\< \\\\") == @[tkCommand, tkCommand]
    check texts("\\<\\!\\(\\\\") == @["<", "!", "(", "\\"]

  test "a backslash before anything else is an error":
    checkFails("c \\ d", 1, 3)
    checkFails("c \\", 1, 3)

suite "numbers":
  test "a dotted duration is an integer and dots":
    check kinds("4..") == @[tkInt, tkDot, tkDot]
    check texts("16.") == @["16", "."]

  test "digits on both sides of a dot make a real":
    check kinds("4.5") == @[tkReal]
    check texts("10.25") == @["10.25"]

  test "a minus sign is not part of the number":
    check kinds("-1") == @[tkDash, tkInt]

  test "a note splits into pitch, octave, duration and dot":
    check kinds("cis'4.") == @[tkWord, tkQuote, tkInt, tkDot]

suite "strings":
  test "a string's text has no quotes":
    check kinds("\"Allegro % {\"") == @[tkString]
    check texts("\"Allegro % {\" \"\"") == @["Allegro % {", ""]

  test "escapes are resolved":
    check texts("""  "a\"b\\c\nd\te\'f"  """) == @["a\"b\\c\nd\te'f"]

  test "a backslash before any other character is kept":
    check texts("""  "a\qb"  """) == @["a\\qb"]

  test "a string can span lines":
    check texts("\"a\nb\"") == @["a\nb"]
    check positions("\"a\nb\" c") == @[(1, 1), (2, 4)]

  test "an unclosed string is reported where it opens":
    checkFails("c\n \"abc", 2, 2)
    checkFails("\"abc\\", 1, 1)

suite "Scheme":
  test "an expression is one token with its source text":
    for source in [
      "##t", "#-3.5", "#'color", "#UP", "$foo", "#@foo", "#\"a \\\" b\"", "#'(1 . 2)",
      "##(1 2)", "#`(a ,b)", "#(define (f x)\n  (* x 2))",
    ]:
      check kinds(source) == @[tkScheme]
      check texts(source) == @[source]

  test "there may be blanks before an expression":
    check texts("# 0 c") == @["# 0", "c"]
    check texts("#' color #\n(a b)") == @["#' color", "#\n(a b)"]
    checkFails("c # ", 1, 3)

  test "an atom ends at whitespace or a parenthesis":
    check texts("#UP c") == @["#UP", "c"]
    check texts("#UP)") == @["#UP", ")"]

  test "an atom does not end at a brace":
    check texts("#3} }") == @["#3}", "}"]

  test "a list ends at its closing parenthesis":
    check texts("#(a (b))c") == @["#(a (b))", "c"]

  test "parentheses in strings, comments and characters do not count":
    for source in ["#(a \")\" b)", "#(a ; )\n b)", "#(a #\\) b)", "#(a #\\\" b)"]:
      check texts(source) == @[source]

  test "a list may contain LilyPond code":
    check texts("#(f #{ c4( d) #})") == @["#(f #{ c4( d) #})"]

  test "positions continue after a list":
    check positions("#(a\n b) c") == @[(1, 1), (2, 5)]

  test "an unclosed list is reported where it opens":
    checkFails("c #(a (b)", 1, 4)
    checkFails("#(a #\\", 1, 2)

  test "a hash or dollar sign needs an expression":
    checkFails("# )", 1, 1)
    checkFails("c $", 1, 3)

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
