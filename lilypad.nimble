# Package

version       = "0.1.0"
author        = "Lihui Zhang"
description   = "A tool to turn Lilypond files into MusicXML"
license       = "GPL-3.0-only"
srcDir        = "src"
bin           = @["lilypad"]


# Dependencies

requires "nim >= 2.2.10"
requires "unittest2 >= 0.3.1"
taskRequires "lint", "lint == 1.3.6"


# Tasks

task format, "Format all Nim files, using nph 0.7.0":
  exec "nph ."

task lint, "Look for unused code, inconsistent names and broken project rules":
  # A check only fails if its hint is on, so --hints:off would turn off most of this.
  const check = "nim check --hint:all:off --hint:XDeclaredButNotUsed:on --hint:Name:on " &
    "--hintAsError:XDeclaredButNotUsed --styleCheck:error --warningAsError:UnusedImport "
  exec check & "src/lilypad.nim"
  for file in listFiles("tests"):
    if file.endsWith(".nim"):
      exec check & file
  exec "nim r --hints:off linter.nim"
