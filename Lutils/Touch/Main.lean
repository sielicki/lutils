-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.UnixTime

namespace Lutils

@[extern "lu_touch"] private opaque touchPath (file : @& String)
    (atime : Int64) (ansec : UInt32) (mtime : Int64) (mnsec : UInt32)
    (useNow noCreate access modify : Bool) : IO Unit

private inductive Adjustment where
  | seconds (amount : Int)
  | years (amount : Int)

private def adjustment (date : String) : Option Adjustment := do
  let input := if date.startsWith "now " then (date.drop 4).copy else date
  let [number, unit] := input.splitOn " " | none
  let amount ← (if number.startsWith "+" then (number.drop 1).copy else number).toInt?
  guard (amount.natAbs ≤ 100000)
  match unit with
  | "year" | "years" => some (.years amount)
  | "day" | "days" => some (.seconds (amount * 86400))
  | "hour" | "hours" => some (.seconds (amount * 3600))
  | _ => none

private def shiftTime (change : Adjustment) (stamp : UnixTime) : IO UnixTime := do
  let seconds ← match change with
    | .seconds amount => pure (stamp.seconds + amount)
    | .years amount => do
      let day := Std.Time.PlainDate.ofEpochDay (.ofInt (stamp.seconds / 86400))
      -- Start at day one so a leap day rolls forward in a common year.
      let year := day.year.toInt + amount
      let some first := Std.Time.PlainDate.ofYearMonthDay? (.ofInt year) day.month (.ofNat 1)
        | throw (IO.userError "invalid year")
      pure ((first.toEpochDay.toInt + day.day.val - 1) * 86400 + stamp.seconds % 86400)
  let some result := UnixTime.ofNanos? (seconds * 1000000000 + stamp.nanos.val)
    | throw (IO.userError "timestamp out of range")
  return result

private def fromFileTime (t : IO.FS.SystemTime) : IO UnixTime := do
  let some stamp := UnixTime.ofNanos? (t.sec * 1000000000 + t.nsec.toNat)
    | throw (IO.userError "reference timestamp out of range")
  return stamp

private def touchTimes (reference date : String) : IO (UnixTime × UnixTime) := do
  let relative := date.startsWith "+" || date.startsWith "-" || date.startsWith "now "
  if reference.isEmpty && !relative then
    let stamp ← UnixTime.resolve date
    return (stamp, stamp)
  let times ← if reference.isEmpty then do
      let now ← UnixTime.resolve "now"
      pure (now, now)
    else do
      let metaData ← (System.FilePath.mk reference).metadata
      pure (← fromFileTime metaData.accessed, ← fromFileTime metaData.modified)
  if date.isEmpty then return times
  if relative then
    let some change := adjustment date | throw (IO.userError "invalid relative timestamp")
    return (← shiftTime change times.1, ← shiftTime change times.2)
  let stamp ← UnixTime.resolve date
  return (stamp, stamp)

private def compactTimestamp (stamp : String) : IO String := do
  let parts := stamp.splitOn "."
  let digits := parts.headD ""
  let sec := (parts[1]?).getD "00"
  unless parts.length <= 2 && sec.length == 2 && digits.length == 12 &&
      digits.toList.all Char.isDigit && sec.toList.all Char.isDigit do
    throw (IO.userError "expected YYYYMMDDhhmm[.ss]")
  let field := fun n : Nat => ((digits.drop n).take 2).copy
  return (digits.take 4).copy ++ "-" ++ field 4 ++ "-" ++ field 6 ++
    "T" ++ field 8 ++ ":" ++ field 10 ++ ":" ++ sec ++ "Z"

/-- Expand clusters up to a value option such as -mrFILE. -/
private def touchArgs (args : List String) : IO TextApplet.Args := do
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
  TextApplet.parse words.toList ["-a", "-m", "-c", "--no-create"]
    ["-d", "--date", "-r", "--reference", "-t"]

def runTouch : Applet := fun prog args => do
  let usage := "touch [-amc] [-r FILE] [-d DATE | -t YYYYMMDDhhmm[.ss]] FILE..."
  if let some code ← handleMetaFlags prog usage args then return code
  try
    let opts ← touchArgs args
    let mut reference := ""
    let mut date := ""
    let mut compact := false
    for (key, val) in opts.options.reverse do
      if val.isEmpty then throw (IO.userError s!"empty argument for {key}")
      if key == "-r" || key == "--reference" then reference := val
      else if key == "-t" then
        if !date.isEmpty then throw (IO.userError "multiple time sources")
        date ← compactTimestamp val
        compact := true
      else
        if compact then throw (IO.userError "multiple time sources")
        date := val
    if compact && !reference.isEmpty then throw (IO.userError "multiple time sources")
    if opts.operands.isEmpty then throw (IO.userError "missing operand")
    let skip := opts.has "-c" || opts.has "--no-create"
    let mut code := exitOk
    for file in opts.operands do
      try
        let access := opts.has "-a"
        let modify := opts.has "-m"
        if date.isEmpty && reference.isEmpty then
          touchPath file 0 0 0 0 true skip access modify
        else
          let (a, m) ← touchTimes reference date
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
