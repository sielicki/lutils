-- SPDX-License-Identifier: Apache-2.0
import Lutils.Touch.Time

namespace Lutils

@[extern "lu_touch"] private opaque touchPath (file : @& String)
    (atime : Int64) (ansec : UInt32) (mtime : Int64) (mnsec : UInt32)
    (useNow noCreate access modify : Bool) : IO Unit

namespace Touch

private def compactTimestamp (stamp : String) : Except String String := do
  let parts := stamp.splitOn "."
  let digits := parts.headD ""
  let sec := (parts[1]?).getD "00"
  unless parts.length <= 2 && sec.length == 2 && digits.length == 12 &&
      digits.toList.all Char.isDigit && sec.toList.all Char.isDigit do
    throw "expected YYYYMMDDhhmm[.ss]"
  let field := fun n : Nat => ((digits.drop n).take 2).copy
  return (digits.take 4).copy ++ "-" ++ field 4 ++ "-" ++ field 6 ++
    "T" ++ field 8 ++ ":" ++ field 10 ++ ":" ++ sec ++ "Z"

/-- Expand clusters up to a value option such as -mrFILE. -/
private def touchArgs (args : List String) : Except String TextApplet.Args := do
  let mut words := #[]
  let mut needValue := false
  let mut literal := false
  for arg in args do
    if literal || needValue then
      words := words.push arg
      needValue := false
    else if arg.startsWith "--" || !arg.startsWith "-" || arg == "-" then
      words := words.push arg
      literal := arg == "--"
      needValue := arg == "--date" || arg == "--reference"
    else
      let (flags, rest) := arg.toList.tail.span (fun c => !"drt".toList.contains c)
      for c in flags do words := words.push ("-" ++ String.singleton c)
      if !rest.isEmpty then
        words := words.push ("-" ++ String.ofList rest)
        needValue := rest.length == 1
  TextApplet.parseArgs words.toList ["-a", "-m", "-c", "--no-create"]
    ["-d", "--date", "-r", "--reference", "-t"]

structure Options where
  files : List String
  reference : String
  date : String
  skip : Bool
  access : Bool
  modify : Bool

def options (args : List String) : Except String Options := do
  let opts ← touchArgs args
  let mut reference := ""
  let mut date := ""
  let mut compact := false
  for (key, val) in opts.options.reverse do
    if val.isEmpty then throw s!"empty argument for {key}"
    if key == "-r" || key == "--reference" then reference := val
    else if key == "-t" then
      if !date.isEmpty then throw "multiple time sources"
      date ← compactTimestamp val
      compact := true
    else
      if compact then throw "multiple time sources"
      date := val
  if compact && !reference.isEmpty then throw "multiple time sources"
  if opts.operands.isEmpty then throw "missing operand"
  let skip := opts.has "-c" || opts.has "--no-create"
  let access := opts.has "-a"
  let modify := opts.has "-m"
  -- With neither selector, update both times.
  return ⟨opts.operands, reference, date, skip, access || !modify, modify || !access⟩

#guard (compactTimestamp "202402291230.59").toOption == some "2024-02-29T12:30:59Z"
#guard (compactTimestamp "202402291230.1").toOption.isNone
#guard ((options ["-amrfile", "--", "-target"]).toOption.map
  (fun o => (o.access, o.modify, o.reference, o.files))) == some (true, true, "file", ["-target"])
#guard (options ["-t", "202402291230", "-r", "ref", "out"]).toOption.isNone
#guard ((options ["file"]).toOption.map (fun o => (o.access, o.modify))) == some (true, true)
#guard ((options ["-m", "file"]).toOption.map (fun o => (o.access, o.modify))) == some (false, true)

/-- The syscall's nanosecond field receives the full normalized fraction. -/
theorem nanos_exact (stamp : UnixTime) : stamp.nanos.val.toUInt32.toNat = stamp.nanos.val :=
  Nat.mod_eq_of_lt (show stamp.nanos.val < 2 ^ 32 by omega)

private def touchTimes (reference date : String) : IO (UnixTime × UnixTime) := do
  let relative := date.startsWith "+" || date.startsWith "-" || date.startsWith "now "
  if reference.isEmpty && !relative then
    let stamp ← UnixTime.resolve date
    return (stamp, stamp)
  let times ← if reference.isEmpty then do
      let now ← UnixTime.Source.now.resolve
      pure (now, now)
    else do
      let metaData ← (System.FilePath.mk reference).metadata
      IO.ofExcept do
        return (← fromFileTime metaData.accessed, ← fromFileTime metaData.modified)
  if date.isEmpty then return times
  if relative then
    return ← IO.ofExcept do
      let some change := adjustment date | throw "invalid relative timestamp"
      return (← shiftTime change times.1, ← shiftTime change times.2)
  let stamp ← UnixTime.resolve date
  return (stamp, stamp)

end Touch

def runTouch : Applet := fun prog args => do
  let usage := "touch [-amc] [-r FILE] [-d DATE | -t YYYYMMDDhhmm[.ss]] FILE..."
  if let some code ← handleMetaFlags prog usage args then return code
  try
    let ⟨files, reference, date, skip, access, modify⟩ ← IO.ofExcept (Touch.options args)
    let mut code := exitOk
    for file in files do
      try
        if date.isEmpty && reference.isEmpty then
          touchPath file 0 0 0 0 true skip access modify
        else
          let (a, m) ← Touch.touchTimes reference date
          touchPath file a.seconds.toInt64 a.nanos.val.toUInt32 m.seconds.toInt64
            m.nanos.val.toUInt32 false skip access modify
      catch e =>
        reportFileError prog file e
        code := exitFail
    return code
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `touch`. -/
abbrev TouchApplet := AppletTag "touch" runTouch

end Lutils
