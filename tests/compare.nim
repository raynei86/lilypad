## Compares lilypad with LilyPond, over the scores in `tests/scores` and over random music.
##
##   nim r tests/compare.nim        # with other random music each time
##   nim r tests/compare.nim 1234   # with the same music as in an earlier run
##
## `log.ily` makes LilyPond log its notes, bars and signs. They have to be the same in the MusicXML.
## Repeats are also played as their signs say, and compared with what LilyPond writes out.

import
  std/[
    algorithm, os, osproc, random, rationals, sequtils, strutils, tables, tempfiles,
    times, xmlparser, xmltree,
  ]
import lilypad/[lexer, musicxml, parser, voice]
import randommusic

const
  Here = currentSourcePath.parentDir
  Batches = 16 ## Of random scores. LilyPond reads each of them as one file.
  BatchSize = 25
  MaxReported = 20
  NoteTypes = [
    "1024th", "512th", "256th", "128th", "64th", "32nd", "16th", "eighth", "quarter",
    "half", "whole", "breve", "long", "maxima",
  ]

type
  Moment = Rational[int] ## In whole notes since the beginning of the score.

  Event = object
    ## A note or rest in LilyPond, or an element in MusicXML that is a part of one.
    at, length: Moment
    pitch: string ## Such as `C4/1` for a C sharp. Empty for a rest.
    bar: int
    key, clef: string
    isHidden: bool ## Whether it is a rest that does not show.
    position: Moment ## Where it is in the bar. Only in LilyPond.
    tiedBefore, tiedAfter: bool ## Only in MusicXML. LilyPond has a list of its ties.

  Mark = tuple[at: Moment, text: string]
    ## A repeat sign, `|:` or `:|`, an ending such as `[1,3`, or an end of a tie: `C4/1~` or
    ## `~C4/1`.

  Log = object ## A score in LilyPond.
    events: seq[Event]
    marks: seq[Mark]

  Measure = object ## A measure in MusicXML.
    at, length: Moment
    isSplit: bool ## Whether it goes on with the bar before it.
    goesBack: int ## How often the music is played before its end sign, or 0 without one.
    startsRepeat, endsEnding: bool
    ending: seq[int] ## The numbers of the ending that starts here.
    events: seq[Event]

  Source = object
    name: string
    text: string
    documents: seq[string] ## What lilypad makes of it.

func toMoment(text: string): Moment =
  ## Reads `3/4`, `-1/4` or `2`.
  let parts = text.split('/')
  result = parts[0].parseInt // (if parts.len > 1: parts[1].parseInt else: 1)

proc convert(source: string): seq[string] =
  ## Does the same as the command line.
  let parsed = parse(source)
  for warning in parsed.warnings:
    if warning.unsupported != "":
      raise newException(ExportError, warning.unsupported & " is not supported yet")
  for score in scores(parsed.music):
    result.add score.toMusicXml

proc readLog(path: string): seq[Log] =
  ## The scores that LilyPond found. See `log.ily` for the format.
  if not fileExists(path): # LilyPond stopped before it got to `log.ily`
    return
  var logs: OrderedTable[int, Log]
  for line in lines(path):
    let words = line.splitWhitespace
    let (kind, at) = (words[1], words[2].toMoment)
    let log = addr logs.mgetOrPut(words[0].parseInt, Log())
    case kind
    of "tie":
      log.marks.add (at, words[3] & "~")
      log.marks.add (words[4].toMoment, "~" & words[5])
    of "ending":
      log.marks.add (at, "[" & words[3])
    of "barline":
      if words[3] in [".|:", ":..:"]:
        log.marks.add (at, "|:")
      if words[3] in [":|.", ":..:"]:
        log.marks.add (at, ":|")
    else:
      var event = Event(at: at, length: words[3].toMoment, isHidden: kind == "skip")
      if kind == "note":
        event.pitch = words[4]
      event.bar = words[5].parseInt
      event.position = words[6].toMoment
      event.key = words[7]
      event.clef = words[8]
      log.events.add event
  # A score without notes has barlines at most. Lilypad leaves it out.
  result = toSeq(logs.values).filterIt(it.events.len > 0)

func text(node: XmlNode, tag, default: string): string =
  let child = node.child(tag)
  result = if child.isNil: default else: child.innerText

proc readMeasures(document: string): seq[Measure] =
  var now = 0 // 1
  var bar = 0
  var unit = 1 // 1 # what `duration` counts
  var key, clef: string
  for node in parseXml(document).findAll("measure"):
    var measure = Measure(at: now)
    if node.attr("number")[0] in Digits:
      bar = node.attr("number").parseInt
    else:
      measure.isSplit = true
    for child in node:
      case child.tag
      of "attributes":
        for change in child:
          case change.tag
          of "divisions":
            unit = 1 // (4 * change.innerText.parseInt)
          of "key":
            key = change.text("fifths", "")
          of "clef":
            # Counted from the middle line, as in LilyPond.
            let line = 2 * change.text("line", "").parseInt - 6
            let octaves = 7 * change.text("clef-octave-change", "0").parseInt
            clef = "clefs." & change.text("sign", "") & "/" & $line & "/" & $octaves
          else:
            discard
      of "barline":
        let ending = child.child("ending")
        if not ending.isNil:
          if ending.attr("type") == "start":
            measure.ending = ending.attr("number").split(", ").mapIt(it.parseInt)
          else:
            measure.endsEnding = true
        let sign = child.child("repeat")
        if not sign.isNil:
          if sign.attr("direction") == "forward":
            measure.startsRepeat = true
          else:
            measure.goesBack =
              if sign.attr("times") == "":
                2
              else:
                sign.attr("times").parseInt
      of "note":
        let ties = child.findAll("tie").mapIt(it.attr("type"))
        var event = Event(
          at: now,
          length: unit * child.text("duration", "").parseInt.toRational,
          bar: bar,
          key: key,
          clef: clef,
          isHidden: child.attr("print-object") == "no",
          tiedBefore: "stop" in ties,
          tiedAfter: "start" in ties,
        )
        let pitch = child.child("pitch")
        if not pitch.isNil:
          event.pitch =
            pitch.text("step", "") & pitch.text("octave", "") & "/" &
            pitch.text("alter", "0")
        if child.child("chord").isNil:
          now += event.length
        else: # it sounds together with the element before
          event.at -= event.length
        measure.events.add event
        # How it looks has to agree with how long it is.
        let written = child.text("type", "")
        if written != "":
          let undotted = (1 shl NoteTypes.find(written)) // 1024
          let dots = 1 shl child.findAll("dot").len
          doAssert undotted * ((2 * dots - 1) // dots) == event.length
        doAssert ties == child.findAll("tied").mapIt(it.attr("type"))
      else:
        discard
    measure.length = now - measure.at
    result.add measure

func signs(measures: seq[Measure]): seq[Mark] =
  for measure in measures:
    if measure.startsRepeat:
      result.add (measure.at, "|:")
    if measure.ending.len > 0:
      result.add (measure.at, "[" & measure.ending.join(","))
    if measure.goesBack > 0:
      result.add (measure.at + measure.length, ":|")

func without(marks, others: seq[Mark]): seq[Mark] =
  result = marks
  for mark in others:
    let i = result.find(mark)
    if i >= 0:
      result.delete(i)

func played(measures: seq[Measure]): seq[Event] =
  ## All notes and rests in the order that the signs ask for.
  var now = 0 // 1
  var i, start = 0
  var pass, times = 1 # of the current repeat
  while i < measures.len:
    let measure = measures[i]
    if measure.startsRepeat and i != start:
      start = i
      pass = 1
      times = 1
    var goesBack = false
    if measure.ending.len > 0 and pass notin measure.ending:
      while not measures[i].endsEnding:
        inc i
      times = max(times, measures[i].goesBack)
      # If no ending is for this time, it has no notes.
      let isLast = i == measures.high or measures[i + 1].ending.len == 0
      goesBack = isLast and pass < times
    else:
      for event in measure.events:
        result.add event
        result[^1].at += now - measure.at
      now += measure.length
      times = max(times, measure.goesBack)
      goesBack = pass < measure.goesBack
    if goesBack:
      inc pass
      i = start
    else:
      inc i

func sound(events: seq[Event]): seq[tuple[at, until: Moment, pitches: seq[string]]] =
  ## What sounds when. Barlines are at other places once a repeat is written out, and then notes are
  ## split differently. So this does not tell a repeated note from a long one.
  var chords: OrderedTable[(Moment, Moment), seq[string]]
  for event in events:
    if event.pitch != "":
      chords.mgetOrPut((event.at, event.at + event.length), @[]).add event.pitch
  for (time, pitches) in chords.pairs:
    let pitches = pitches.sorted.deduplicate(isSorted = true)
    if result.len > 0 and result[^1].until == time[0] and result[^1].pitches == pitches:
      result[^1].until = time[1]
    else:
      result.add (time[0], time[1], pitches)

proc differences(measures: seq[Measure], log, unfolded: Log): seq[string] =
  ## Compares a score with what LilyPond makes of it. `unfolded` has its repeats written out.
  var marks = measures.signs
  var pieces: Table[(Moment, string), seq[Event]]
  for measure in measures:
    for event in measure.events:
      pieces.mgetOrPut((event.at, event.pitch), @[]).add event

  for event in log.events:
    let name = if event.pitch == "": "rest" else: event.pitch
    let where = $event.at & ", " & name & ": "

    # Finds the elements that make up this note or rest.
    var found: seq[Event]
    var at = event.at
    let until = event.at + event.length
    while at < until and pieces.getOrDefault((at, event.pitch)).len > 0:
      found.add pieces[(at, event.pitch)].pop
      at += found[^1].length

    if at != until:
      result.add where & "missing or not as long as " & $event.length
    else:
      # LilyPond counts a pickup as part of the bar after it.
      if found[0].bar != event.bar and
          not (found[0].bar == event.bar - 1 and event.position < 0 // 1):
        result.add where & "in bar " & $found[0].bar & " instead of " & $event.bar
      if found.anyIt(it.isHidden != event.isHidden):
        result.add where & "should " & (if event.isHidden: "not " else: "") & "show"
      if event.pitch != "":
        if (found[0].key, found[0].clef) != (event.key, event.clef):
          result.add where & "wrong key or clef"
        for i in 1 .. found.high:
          if not (found[i - 1].tiedAfter and found[i].tiedBefore):
            result.add where & "split without a tie"
        if found[0].tiedBefore:
          marks.add (event.at, "~" & event.pitch)
        if found[^1].tiedAfter:
          marks.add (event.at, event.pitch & "~")

    if event.position >= 0 // 1: # not in a pickup
      # After an ending that goes back, a bar can begin in the middle.
      var barStart = event.at - event.position
      for mark in log.marks:
        if mark.text[0] in {'[', ':'} and mark.at <= event.at:
          barStart = max(barStart, mark.at)
      if not measures.anyIt(it.at == barStart):
        result.add where & "no barline at " & $barStart
      if measures.anyIt(it.at > barStart and it.at <= event.at and not it.isSplit):
        result.add where & "a barline too many after " & $barStart

  for left in pieces.values:
    # LilyPond does not log `\skip`.
    for event in left.filterIt(not it.isHidden):
      let name = if event.pitch == "": "rest" else: event.pitch
      result.add $event.at & ", " & name & ": LilyPond does not have it"

  for mark in marks.without(log.marks):
    result.add $mark.at & ": LilyPond has no " & mark.text
  for mark in log.marks.without(marks):
    result.add $mark.at & ": " & mark.text & " is missing"

  let (ours, theirs) = (measures.played.sound, unfolded.events.sound)
  for i in 0 ..< max(ours.len, theirs.len):
    if i >= ours.len or i >= theirs.len or ours[i] != theirs[i]:
      result.add "the repeats sound different from chord " & $(i + 1) & " on"
      break

proc realScores(): seq[Source] =
  ## Those in `tests/scores` that lilypad can convert so far.
  for path in walkFiles(Here / "scores" / "*.ly"):
    var source = Source(name: path.splitFile.name, text: readFile(path))
    try:
      source.documents = convert(source.text)
      result.add source
    except SourceError, ExportError:
      discard

proc randomScores(rand: var Rand, name: string): Source =
  result = Source(name: name, text: Melody & "\n")
  while result.documents.len < BatchSize:
    let score = randomScore(rand)
    try:
      result.documents.add convert(Melody & "\n" & score)
      result.text.add score & "\n"
    except SourceError, ExportError:
      # Octaves can add up to more than MusicXML has. Anything else should work.
      let message = getCurrentExceptionMsg()
      if "MusicXML has no octave" notin message:
        quit("cannot convert this: " & message & "\n" & Melody & "\n" & score)

proc runLilyPond(sources: seq[Source], dir: string) =
  ## Logs each source twice, the second time with its repeats written out.
  var commands: seq[string]
  for source in sources:
    let unfolded = source.text.multiReplace(
      ("\\repeat volta", "\\repeat unfold"), ("\\repeat \"volta\"", "\\repeat unfold")
    )
    for (name, text) in {source.name: source.text, source.name & "-unfolded": unfolded}:
      let path = dir / name
      writeFile(path & ".ly", "\\include \"" & Here / "log.ily" & "\"\n" & text)
      commands.add "lilypond --loglevel=ERROR -dno-print-pages -o " & quoteShell(path) &
        " " & quoteShell(path & ".ly") & " > " & quoteShell(path & ".out") & " 2>&1"
  # Some old scores have settings that LilyPond complains about, so it may well fail.
  discard execProcesses(commands, n = max(1, countProcessors() div 2))

proc compare(sources: seq[Source]): int =
  ## Prints all differences and returns how many there are.
  let dir = createTempDir("lilypad", "")
  defer:
    removeDir(dir)
  runLilyPond(sources, dir)

  var scores, notes, signs = 0
  for source in sources:
    let logs = readLog(dir / source.name & ".log")
    let unfolded = readLog(dir / source.name & "-unfolded.log")
    if logs.len != source.documents.len or unfolded.len != logs.len:
      echo source.name,
        ": ", source.documents.len, " scores, but LilyPond has ", logs.len
      echo readFile(dir / source.name & ".out")
      inc result
    else:
      for i, document in source.documents:
        let found = readMeasures(document).differences(logs[i], unfolded[i])
        inc scores
        notes += logs[i].events.countIt(it.pitch != "")
        signs += logs[i].marks.countIt(it.text[0] in {'|', ':', '['})
        result += found.len
        if found.len > 0:
          echo source.name, ", score ", i + 1, ":"
          for difference in found[0 ..< min(found.len, MaxReported)]:
            echo "  ", difference
          if source.name.startsWith("random"):
            echo "  ", source.text.splitLines[i + 1]
  echo scores, " scores with ", notes, " notes and ", signs, " repeat signs and endings"

proc main() =
  if findExe("lilypond") == "":
    quit("LilyPond is not installed. This was written for version 2.27.6.")
  let seed =
    if paramCount() > 0:
      paramStr(1).parseInt
    else:
      int(getTime().toUnix mod 1_000_000)
  echo "random music from seed ", seed

  var sources = realScores()
  var rand = initRand(seed)
  for i in 1 .. Batches:
    sources.add randomScores(rand, "random" & $i)
  let found = compare(sources)
  if found > 0:
    quit($found & " differences")
  echo "no differences"

when isMainModule:
  main()
