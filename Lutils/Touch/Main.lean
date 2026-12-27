-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_touch"] private opaque touchPath (file reference date : @& String)
    (noCreate access modify : Bool) : IO Unit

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
        touchPath file reference date skip (opts.has "-a") (opts.has "-m")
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
