import std/[parseopt, strutils]
import lilypad/lexer

const Usage = """
Usage: lilypad [options] FILE

  --tokens    print the tokens in FILE, for debugging
  -h, --help  show this help"""

proc printTokens(path: string) =
  ## Prints tokens as they are read, so that those before an error still show up.
  var lexer = initLexer(readFile(path))
  var token = lexer.next()
  while token.kind != tkEof:
    echo token.line, ":", token.col, "\t", token.kind, "\t", token.text.replace("\n", "\\n")
    token = lexer.next()

proc main() =
  var path = ""
  var tokens = false
  for kind, key, _ in getopt():
    case kind
    of cmdArgument:
      if path.len > 0:
        quit("lilypad: expected only one file\n\n" & Usage)
      path = key
    of cmdLongOption, cmdShortOption:
      case key
      of "tokens":
        tokens = true
      of "help", "h":
        echo Usage
        return
      else:
        let dashes = if kind == cmdLongOption: "--" else: "-"
        quit("lilypad: unknown option " & dashes & key & "\n\n" & Usage)
    of cmdEnd:
      discard

  if path.len == 0:
    quit("lilypad: expected a file\n\n" & Usage)
  if not tokens:
    quit("lilypad: converting to MusicXML is not implemented yet, only --tokens is")

  try:
    printTokens(path)
  except SourceError as e:
    quit(path & ":" & e.msg)
  except IOError as e:
    quit("lilypad: " & e.msg)

when isMainModule:
  main()
