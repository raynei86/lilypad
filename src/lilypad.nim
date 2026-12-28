import std/[options, parseopt, strutils]
import lilypad/[lexer, music, parser]

const Usage = """
Usage: lilypad [options] FILE

  --tokens    print the tokens in FILE, for debugging
  --tree      print the music as the parser reads it, for debugging
  -h, --help  show this help"""

proc printTokens(path: string) =
  ## Prints tokens as they are read, so that those before an error still show up.
  var lexer = initLexer(readFile(path))
  var token = lexer.next()
  while token.kind != tkEof:
    echo token.line, ":", token.col, "\t", token.kind, "\t", token.text.replace("\n", "\\n")
    token = lexer.next()

proc printTree(items: seq[Music], indent = "") =
  ## Prints music as LilyPond source, with one element per line.
  for item in items:
    case item.kind
    of mkSequence:
      echo indent, "{"
      printTree(item.items, indent & "  ")
      echo indent, "}"
    of mkRelative:
      let reference = if item.reference.isSome: $item.reference.get & " " else: ""
      echo indent, "\\relative ", reference, "{"
      printTree(item.body, indent & "  ")
      echo indent, "}"
    else:
      echo indent, item

proc readMusic(path: string): seq[Music] =
  ## Parses a file and prints the warnings.
  let parsed = parse(readFile(path))
  for warning in parsed.warnings:
    stderr.writeLine path, ":", warning
  result = parsed.music

proc main() =
  var path = ""
  var tokens, tree = false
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
      of "tree":
        tree = true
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
  if tokens and tree:
    quit("lilypad: --tokens and --tree cannot be combined\n\n" & Usage)

  try:
    if tokens:
      printTokens(path)
    elif tree:
      printTree(readMusic(path))
    else:
      discard readMusic(path)
      quit("lilypad: exporting to MusicXML is not implemented yet, use --tree to see the music")
  except SourceError as e:
    quit(path & ":" & e.msg)
  except IOError as e:
    quit("lilypad: " & e.msg)

when isMainModule:
  main()
