import std/[algorithm, os, osproc, strutils, tempfiles]
import unittest2

const Project = currentSourcePath.parentDir.parentDir

let dir = createTempDir("lilypad", "")
let binary = dir / "lilypad".addFileExt(ExeExt)
let build = execCmdEx(
  quoteShellCommand(
    [
      getCurrentCompilerExe(),
      "c",
      "--hints:off",
      "--nimcache:" & dir / "nimcache",
      "-o:" & binary,
      Project / "src" / "lilypad.nim",
    ]
  )
)
doAssert build.exitCode == 0, build.output

let current = dir / "current"
createDir(current)

proc run(args: varargs[string]): tuple[output: string, exitCode: int] =
  execCmdEx(quoteShellCommand(@[binary] & @args), workingDir = current)

proc written(): seq[string] =
  ## The names of the files that were written since the last call. Removes them.
  for file in walkDir(current):
    result.add file.path.extractFilename
    removeFile(file.path)
  result.sort()

proc score(source: string): string =
  result = dir / "score.ly"
  writeFile(result, source)

suite "lilypad --tokens":
  test "prints position, kind and text of each token":
    check run("--tokens", score("c4\n\\f")) ==
      ("1:1\tword\tc\n1:2\tinteger\t4\n2:1\tcommand\tf\n", 0)

  test "keeps a token with a newline on one line":
    check run("--tokens", score("\"a\nb\"")) == ("1:1\tstring\ta\\nb\n", 0)

  test "the option may follow the file":
    check run(score("c"), "--tokens") == ("1:1\tword\tc\n", 0)

  test "stops at a lexing error and names the place":
    let path = score("c &")
    check run("--tokens", path) ==
      ("1:1\tword\tc\n" & path & ":1:3: unexpected character \"&\"\n", 1)

  test "reports a file that cannot be read":
    let (output, exitCode) = run("--tokens", dir / "missing.ly")
    check exitCode == 1
    check output.startsWith("lilypad: ")
    check "missing.ly" in output
    check "Traceback" notin output

suite "lilypad --tree":
  test "prints the music with one element per line":
    check run(
      "--tree", score("mel = \\relative c' { \\key d \\minor c4 { d } }\n\\mel")
    ) == (
      """
\relative c' {
  \key d \minor
  c4
  {
    d4
  }
}
""", 0,
    )

  test "prints warnings to stderr":
    let path = score("{ \\stemUp c4 }")
    check run("--tree", path).output.startsWith(
      path & ":1:3: warning: skipped unknown command \\stemUp\n"
    )
    let (output, _) =
      execCmdEx(quoteShellCommand([binary, "--tree", path]), options = {})
    check output == "{\n  c4\n}\n"

  test "stops at simultaneous music and names the place":
    let path = score("{ << c4 e4 >> }")
    check run("--tree", path) ==
      (path & ":1:3: simultaneous music is not supported yet\n", 1)

  test "cannot be combined with --tokens":
    let (output, exitCode) = run("--tree", "--tokens", score("c"))
    check exitCode == 1
    check "Usage: lilypad" in output

suite "lilypad":
  test "writes MusicXML to the current directory and prints the name":
    check run(score("{ c'4 }")) == ("score.musicxml\n", 0)
    check "<step>C</step>" in readFile(current / "score.musicxml")
    check written() == @["score.musicxml"]

  test "writes a file for each score":
    check run(score("{ c'4 } \\book { { d'4 } { e'4 } }")) ==
      ("score.musicxml\nscore-1.musicxml\nscore-2.musicxml\n", 0)
    check "<step>C</step>" in readFile(current / "score.musicxml")
    check "<step>E</step>" in readFile(current / "score-2.musicxml")
    check written() == @["score-1.musicxml", "score-2.musicxml", "score.musicxml"]

  test "prints warnings about what it leaves out":
    let path = score("{ \\stemUp c'4 }")
    check run(path) ==
      (path & ":1:3: warning: skipped unknown command \\stemUp\nscore.musicxml\n", 0)
    check written() == @["score.musicxml"]

  test "stops at a command that changes the notes":
    let path = score("{ c'4 }\n{ \\stemUp \\tuplet 3/2 { c'8 d' e' } }")
    let (output, exitCode) = run(path)
    check exitCode == 1
    check output.endsWith("\n" & path & ":2:11: \\tuplet is not supported yet\n")
    check written().len == 0

  test "stops at another file, since the notes may be in there":
    let path = score("\\include \"notes.ily\" { c'4 }")
    check run(path).output.endsWith(":1:1: \\include is not supported yet\n")
    check written().len == 0

  test "a language file is not another file":
    check run(score("\\include \"english.ly\" { cs'4 }")) == ("score.musicxml\n", 0)
    check written() == @["score.musicxml"]

  test "writes nothing if one of the scores cannot be converted":
    let path = score("{ c'4 } { d'1 e'4*2/3 }")
    check run(path) ==
      (path & ": score 2, bar 2: the length 4*2/3 is not supported yet\n", 1)
    check written().len == 0

  test "says so if there is no music":
    let path = score("\\header { }")
    check run(path) == (path & ": there is no music to convert\n", 1)

suite "lilypad arguments":
  test "--help prints the usage to stdout":
    let (output, exitCode) =
      execCmdEx(quoteShellCommand([binary, "--help"]), options = {})
    check exitCode == 0
    check output.startsWith("Usage: lilypad")

  test "a missing file is a usage error":
    let (output, exitCode) = run("--tokens")
    check exitCode == 1
    check "Usage: lilypad" in output

  test "a second file is a usage error":
    check run("--tokens", "a.ly", "b.ly").exitCode == 1

  test "an unknown option is named":
    let (output, exitCode) = run("--nope", "a.ly")
    check exitCode == 1
    check "--nope" in output

removeDir(dir)
