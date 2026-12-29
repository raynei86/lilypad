## Makes up music for `compare.nim`. It makes no musical sense, but has everything that lilypad can
## convert, in combinations that nobody would think of.

import std/[random, rationals, strutils]

type
  Mode = enum ## What the octaves of the notes count from.
    moRelative
    moFixed
    moAbsolute

  Composer = object
    rand: Rand
    bar: Rational[int] ## The length of a bar.
    position: Rational[int] ## Where in the bar we are. Below zero in a pickup.
    elapsed: Rational[int] ## Counts on like that, but across bars.
    isUnfolded: bool
      ## Whether this is played again somewhere else in the bar. Then there is no way to tell where
      ## the bars begin.
    hasSigns: bool ## Whether this is inside of a `\repeat volta`.
    unfoldsAll: bool ## Whether this is inside of `\unfoldRepeats`.
    keepsTime: bool ## Whether a time signature is not allowed here.

const
  MaxDepth = 3
  Durations = {
    "\\breve": 2 // 1,
    "1": 1 // 1,
    "1*2": 2 // 1,
    "2": 1 // 2,
    "2.": 3 // 4,
    "2..": 7 // 8,
    "2*3/4": 3 // 8,
    "4": 1 // 4,
    "4.": 3 // 8,
    "4*5": 5 // 4,
    "8": 1 // 8,
    "8.": 3 // 16,
    "16": 1 // 16,
    "16.": 3 // 32,
    "32": 1 // 32,
    "64": 1 // 64,
    "128..": 7 // 512,
  }
  Pickups = {"4": 1 // 4, "8": 1 // 8, "8*3": 3 // 8, "16": 1 // 16}
  Times = [(2, 4), (3, 4), (4, 4), (6, 8), (5, 8), (3, 2), (7, 16)]
  # The numbers for `\volta` of each ending, or nothing to leave it out. By how often the repeat is
  # played, which is up to four times.
  Endings = [
    @[@[""]],
    @[@[""], @["", ""], @["1", "2"]],
    @[@["", ""], @["", "", ""], @["1,2", "3"], @["2", "1,3"]],
    @[@["", ""], @["", "", ""], @["1,3", "2", "4"], @["1,3", "2,4"], @["1", "2,3", "4"]],
  ]
  # What may follow a note without changing how it is read.
  Marks =
    ["", "\\fermata", "\\p\\<", "-\\tweak color #red -.", "^\\markup \\bold \"a\""]
  # A variable that the music uses, and its length.
  Melody* = "melody = { d8 f4. 4 }"
  MelodyLength = 3 // 4

proc chance(composer: var Composer, percent: int): bool =
  composer.rand.rand(1 .. 100) <= percent

proc move(composer: var Composer, length: Rational[int]) =
  composer.elapsed += length
  composer.position += length
  while composer.position >= composer.bar:
    composer.position -= composer.bar

proc duration(composer: var Composer): string =
  let (text, length) = composer.rand.sample(Durations)
  composer.move(length)
  result = text

proc pitch(composer: var Composer, mode: Mode): string =
  result = $composer.rand.sample("cdefgab")
  if composer.chance(40):
    result.add composer.rand.sample(["is", "es", "isis", "eses"])
  result.add(
    case mode
    of moRelative:
      composer.rand.sample(["", "", "", "", "", "", "", "", "'", ","])
    of moFixed:
      composer.rand.sample(["", "", "'", ","])
    of moAbsolute:
      composer.rand.sample(["'", "'", "''", "", ","])
  )
  if composer.chance(8):
    result.add composer.rand.sample(["=", "='", "=''"])

proc note(composer: var Composer, mode: Mode): string =
  composer.pitch(mode) & composer.duration

proc tie(composer: var Composer): string =
  ## A tie, usually to the same note.
  result = " ~"
  if composer.chance(70):
    result.add " " & composer.duration

proc key(composer: var Composer): string =
  let tonic = composer.rand.sample(["c", "d", "ees", "fis", "bes", "a", "f"])
  let mode = composer.rand.sample(["major", "minor", "dorian", "lydian", "phrygian"])
  result = "\\key " & tonic & " \\" & mode

proc time(composer: var Composer): string =
  let (beats, unit) = composer.rand.sample(Times)
  composer.bar = beats // unit
  result = "\\time " & $beats & "/" & $unit

proc clef(composer: var Composer): string =
  let name = composer.rand.sample(
    ["treble", "bass", "alto", "tenor", "french", "treble_8", "bass^15"]
  )
  result = "\\clef \"" & name & "\""

proc pickup(composer: var Composer): string =
  let (text, length) = composer.rand.sample(Pickups)
  if length < composer.bar:
    result = "\\partial " & text
    if composer.chance(50): # LilyPond ignores the second one
      result.add " \\partial 32"
    result.add " c" & text
    composer.position = -length
    composer.move(length)

proc fullRest(composer: var Composer): string =
  let bars = composer.rand.rand(1 .. 3)
  let length = composer.bar * bars.toRational
  composer.move(length)
  result = "R1*" & $length.num & "/" & $length.den

proc items(composer: var Composer, mode: Mode, depth, count: int): seq[string]

proc numbers(composer: var Composer, text: string): string =
  ## Writes `1,3` in Scheme at times.
  result = text
  if composer.chance(20):
    result = "#'(" & text.replace(",", " ") & ")"

proc repeat(composer: var Composer, mode: Mode, depth: int, isShort = false): string =
  ## With `isShort`, there is a single short note and then endings, all marked by signs.
  let outside = composer
  # LilyPond can put signs inside of signs, but MusicXML cannot.
  let unfolds =
    composer.unfoldsAll or composer.hasSigns or (not isShort and composer.chance(40))
  let count = composer.rand.rand(
    if unfolds:
      0 .. 3
    else:
      2 .. 4
  )
  let times = max(count, 1)
  if unfolds:
    composer.isUnfolded = true
  else:
    composer.hasSigns = true

  let start = composer.elapsed
  var inside: seq[string]
  if isShort:
    inside.add "d16"
    composer.move(1 // 16)
  else:
    inside.add composer.note(mode)
    inside.add composer.items(mode, depth + 1, composer.rand.rand(0 .. 5))
  var length = (composer.elapsed - start) * times.toRational

  var endings: seq[string]
  if isShort or composer.chance(60):
    let numbers = composer.rand.sample(Endings[times - 1])
    let before = composer
    for i, number in numbers:
      # All of them begin at the same place in the bar.
      composer.position = before.position
      composer.elapsed = before.elapsed
      composer.keepsTime = before.keepsTime or i < numbers.high
      # No signs can say that an ending without notes comes first, but not for the first time.
      var ending: seq[string]
      if composer.chance(85) or (i == 0 and number in ["2", "1,3"]):
        ending.add composer.note(mode)
        ending.add composer.items(mode, depth + 1, composer.rand.rand(0 .. 2))
      let volta =
        if number == "":
          ""
        else:
          "\\volta " & composer.numbers(number) & " "
      endings.add volta & "{ " & ending.join(" ") & " }"
      let plays =
        if number != "":
          number.count(',') + 1
        elif i == 0:
          times - numbers.high
        else:
          1
      length += (composer.elapsed - before.elapsed) * plays.toRational

  composer.isUnfolded = outside.isUnfolded
  composer.hasSigns = outside.hasSigns
  composer.keepsTime = outside.keepsTime
  if unfolds:
    composer.position = outside.position
    composer.elapsed = outside.elapsed
    composer.move(length)

  let hasVolta = not unfolds or (composer.unfoldsAll and composer.chance(70))
  result = "\\repeat " & (if hasVolta: "volta " else: "unfold ")
  result.add (if composer.chance(20): "#" else: "") & $count & " "
  let alternative = " \\alternative { " & endings.join(" ") & " }"
  if inside.len == 1 and composer.chance(60):
    result.add inside[0] & composer.rand.sample(Marks)
    if composer.chance(30):
      result.add " ~"
    if endings.len > 0:
      result.add alternative
  else:
    result.add "{ " & inside.join(" ")
    if endings.len == 0:
      result.add " }"
    elif composer.chance(50) or inside[^1].startsWith("\\repeat"):
      # Inside of the braces, it would belong to the repeat before it.
      result.add " }" & alternative
    else:
      result.add alternative & " }"

proc sequence(composer: var Composer, mode: Mode, depth: int): string =
  ## Braces, with or without a command that changes the octaves.
  var prefix = ""
  var inner = mode
  case composer.rand.rand(1 .. 5)
  of 1:
    prefix = "\\relative " & composer.rand.sample(["c'", "fis''", "bes", "g'"]) & " "
    inner = moRelative
  of 2:
    prefix = "\\relative "
    inner = moRelative
  of 3:
    prefix = "\\fixed " & composer.rand.sample(["c'", "g''", "d"]) & " "
    inner = moFixed
  of 4:
    prefix = "\\absolute "
    inner = moAbsolute
  else:
    discard
  let music = composer.items(inner, depth + 1, composer.rand.rand(1 .. 5))
  result = prefix & "{ " & music.join(" ") & " }"

proc unfoldRepeats(composer: var Composer, mode: Mode, depth: int): string =
  let outside = composer.unfoldsAll
  composer.unfoldsAll = true
  result = "\\unfoldRepeats " & composer.rand.sample(["", "volta ", "tremolo,volta "])
  result.add composer.sequence(mode, depth)
  composer.unfoldsAll = outside

proc item(composer: var Composer, mode: Mode, depth: int): string =
  ## The next piece of music. Empty if what we picked is not possible here.
  let atBarline = composer.position == 0 // 1 and not composer.isUnfolded
  case composer.rand.rand(1 .. 100)
  of 1 .. 40:
    result = composer.note(mode)
    if composer.chance(25):
      result.add composer.tie
  of 41 .. 53:
    var pitches: seq[string]
    for _ in 1 .. composer.rand.rand(2 .. 4):
      pitches.add composer.pitch(mode)
    result = "<" & pitches.join(" ") & ">" & composer.duration
    if composer.chance(40):
      result.add composer.tie
  of 54 .. 58:
    result = "{ " & composer.duration & " }"
  of 59 .. 64:
    result = composer.rand.sample("rs") & composer.duration
  of 65 .. 67:
    result = composer.note(mode) & "\\rest"
  of 68 .. 69:
    result = "\\skip " & composer.duration
  of 70 .. 73:
    if atBarline:
      result = composer.fullRest
  of 74 .. 79:
    if atBarline and not composer.keepsTime:
      result = composer.time
      if composer.chance(30): # only the second one counts
        result.add " " & composer.time
  of 80 .. 83:
    if atBarline:
      result = composer.pickup
  of 84 .. 85:
    result = composer.clef
    if composer.chance(30): # only the second one counts
      result.add " " & composer.clef
  of 86 .. 88:
    result = composer.key
    if composer.chance(30): # only the first one counts
      result.add " " & composer.key
  of 89 .. 90:
    result = "\\octaveCheck " & composer.rand.sample("cdefgab")
    result.add composer.rand.sample(["", "'", "''"])
  of 91 .. 92:
    result = "\\melody"
    composer.move(MelodyLength)
  of 93 .. 96:
    if depth < MaxDepth:
      result = composer.repeat(mode, depth)
  of 97:
    if depth < MaxDepth:
      result = composer.unfoldRepeats(mode, depth)
  else:
    if depth < MaxDepth:
      result = composer.sequence(mode, depth)

proc items(composer: var Composer, mode: Mode, depth, count: int): seq[string] =
  for _ in 1 .. count:
    let item = composer.item(mode, depth)
    if item != "":
      result.add item

proc randomScore*(rand: var Rand): string =
  ## A `\score` on a single line. It needs the variable in `Melody`.
  var composer = Composer(rand: rand, bar: 1 // 1, position: 0 // 1, elapsed: 0 // 1)
  var music: seq[string]
  if composer.chance(50):
    music.add composer.time
  let mode = composer.rand.sample([moRelative, moRelative, moFixed, moAbsolute])
  if composer.bar > 1 // 2 and composer.chance(50):
    music.add "\\partial 2 e4"
    if composer.chance(50): # still in the pickup, so this does not begin a bar
      music.add composer.time
    if composer.chance(50):
      composer.position = -1 // 4
      music.add composer.repeat(mode, 0, isShort = true)
    else:
      music.add "d4"
  else:
    music.add "e4"
    composer.move(1 // 4)

  music.add composer.items(mode, 0, composer.rand.rand(8 .. 25))
  if composer.chance(40): # without a note after them, these do nothing
    music.add composer.rand.sample(["\\partial 4", "\\key d \\major"])
  let prefix =
    case mode
    of moRelative: "\\relative c' "
    of moFixed: "\\fixed c' "
    of moAbsolute: ""
  result = "\\score { " & prefix & "{ " & music.join(" ") & " } }"
  rand = composer.rand
