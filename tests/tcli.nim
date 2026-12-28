import std/[os, osproc, strutils, tempfiles]
import unittest2

const Project = currentSourcePath.parentDir.parentDir

let dir = createTempDir("lilypad", "")
let binary = dir / "lilypad".addFileExt(ExeExt)
let build = execCmdEx(quoteShellCommand([getCurrentCompilerExe(), "c", "--hints:off",
  "--nimcache:" & dir / "nimcache", "-o:" & binary, Project / "src" / "lilypad.nim"]))
doAssert build.exitCode == 0, build.output

proc run(args: varargs[string]): tuple[output: string, exitCode: int] =
  execCmdEx(quoteShellCommand(@[binary] & @args))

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

suite "lilypad arguments":
  test "--help prints the usage to stdout":
    let (output, exitCode) = execCmdEx(quoteShellCommand([binary, "--help"]), options = {})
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

  test "converting says that it is not possible yet":
    let (output, exitCode) = run(score("c"))
    check exitCode == 1
    check "not implemented" in output

removeDir(dir)
