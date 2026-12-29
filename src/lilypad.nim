import std/[os, parseopt, strutils]
import lilypad/[commands, lexer, music, musicxml, parser, voice]

const Usage = """
Usage: lilypad [options] FILE

Turns score.ly into score.musicxml in the current directory. If there are more scores in the file,
they go to score-1.musicxml, score-2.musicxml and so on. Replaces files that already exist.

  --tokens    print the tokens in FILE, for debugging
  --tree      print the music as the parser reads it, for debugging
  -h, --help  show this help"""

proc printTokens(path: string) =
  ## Prints tokens as they are read, so that those before an error still show up.
  var lexer = initLexer(readFile(path))
  var token = lexer.next()
  while token.kind != tkEof:
    echo token.line,
      ":", token.col, "\t", token.kind, "\t", token.text.replace("\n", "\\n")
    token = lexer.next()

proc printTree(items: seq[Music], indent = "") =
  ## Prints music as LilyPond source, with one element per line.
  for item in items:
    if item.kind in Blocks:
      echo indent, item.blockPrefix, "{"
      printTree(item.items, indent & "  ")
      echo indent, "}"
    else:
      echo indent, item

proc readMusic(path: string): ParsedSource =
  ## Parses a file and prints the warnings.
  result = parse(readFile(path))
  for warning in result.warnings:
    stderr.writeLine path, ":", warning

proc convert(path: string) =
  ## Writes a MusicXML file for each score, or none at all if there is an error.
  let source = readMusic(path)
  for warning in source.warnings:
    if warning.command.changesMusic:
      failAt(
        warning.line, warning.col, "\\" & warning.command & " is not supported yet"
      )
  var documents: seq[string]
  for i, score in scores(source.music):
    try:
      documents.add toMusicXml(score)
    except ExportError as e:
      raise newException(ExportError, "score " & $(i + 1) & ", " & e.msg)
  if documents.len == 0:
    raise newException(ExportError, "there is no music to convert")
  for i, document in documents:
    let suffix =
      if i == 0:
        ""
      else:
        "-" & $i
    let name = path.splitFile.name & suffix & ".musicxml"
    writeFile(name, document)
    echo name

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
      printTree(readMusic(path).music)
    else:
      convert(path)
  except SourceError as e:
    quit(path & ":" & e.msg)
  except ExportError as e:
    quit(path & ": " & e.msg)
  except IOError as e:
    quit("lilypad: " & e.msg)

when isMainModule:
  main()
