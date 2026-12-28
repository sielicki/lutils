-- SPDX-License-Identifier: Apache-2.0
/- date utility implementation. -/
import Lutils.Shared.DateFormat
import Lutils.Shared.Locale
import Lutils.Shared.TimeUnits
import Lutils.Touch.Time

namespace Lutils
namespace Date
open Lutils.TimeUnits

inductive Input where
  | single (text : String)
  | reference (path : String)
  | batch (path : String)
  deriving DecidableEq

private def emailFormat := dateFormat% "%a, %d %b %Y %T %z"

private def isoFormat : String → Except String String
  | "date" => .ok (dateFormat% "%F")
  | "hours" => .ok (dateFormat% "%FT%H+00:00")
  | "minutes" => .ok (dateFormat% "%FT%H:%M+00:00")
  | "seconds" => .ok (dateFormat% "%FT%T+00:00")
  | "ns" => .ok (dateFormat% "%FT%T,%N+00:00")
  | _ => .error "invalid ISO 8601 precision"

private def rfcFormat : String → Except String String
  | "date" => .ok (dateFormat% "%F")
  | "seconds" => .ok (dateFormat% "%F %T+00:00")
  | "ns" => .ok (dateFormat% "%F %T.%N+00:00")
  | _ => .error "invalid RFC 3339 precision"

/-- Presets override each other in option order. A +FORMAT operand conflicts
with any preset, and distinct input modes cannot be combined. -/
def dateOptions (args : List String) : Except String (Input × String) := do
  let mut text : Option String := none
  let mut reference : Option String := none
  let mut file : Option String := none
  let mut preset : Option String := none
  let mut operand : Option String := none
  let mut pending : Option String := none
  let mut literal := false
  for arg in args do
    let mut key := arg
    let mut value : Option String := none
    if let some option := pending then
      key := option
      value := some arg
      pending := none
    else if literal || !arg.startsWith "-" || arg == "-" then
      if operand.isSome then throw "extra operand"
      unless arg.startsWith "+" do throw "expected +FORMAT"
      operand := some (arg.drop 1).copy
      continue
    else if arg == "--" then
      literal := true
      continue
    else if arg.startsWith "--" then
      if arg.contains '=' then
        key := (arg.takeWhile (· != '=')).copy
        value := some (arg.drop (key.length + 1)).copy
    else
      -- -u and -R can precede a short option that consumes the rest of the word.
      let (flags, rest) := arg.toList.tail.span (fun c => c == 'u' || c == 'R')
      if flags.contains 'R' then preset := some emailFormat
      let flag :: suffix := rest | continue
      key := "-" ++ String.singleton flag
      if !suffix.isEmpty then value := some (String.ofList suffix)
    match key, value with
    | "--utc", none | "--universal", none | "--uct", none => pure ()
    | "--rfc-email", none | "--rfc-822", none | "--rfc-2822", none =>
      preset := some emailFormat
    | "-I", _ | "--iso-8601", _ => preset := some (← isoFormat (value.getD "date"))
    | "--rfc-3339", some v => preset := some (← rfcFormat v)
    | "-d", some v | "--date", some v => text := some v
    | "-r", some v | "--reference", some v => reference := some v
    | "-f", some v | "--file", some v => file := some v
    | "-d", none | "--date", none | "-r", none | "--reference", none
    | "-f", none | "--file", none | "--rfc-3339", none => pending := some key
    | _, _ => throw s!"unsupported option: {arg}"
  if let some key := pending then throw s!"missing value for {key}"
  let input ← match text, reference, file with
    | t, none, none => pure (Input.single (t.getD "now"))
    | none, some path, none => pure (Input.reference path)
    | none, none, some path => pure (Input.batch path)
    | _, _, _ => throw ("the options to specify dates for printing are mutually exclusive\n" ++
        "Try 'date --help' for more information.")
  if preset.isSome && operand.isSome then throw "multiple output formats specified"
  return (input, (operand <|> preset).getD (dateFormat% "%a %b %e %T %Z %Y"))

#guard (dateOptions ["-Iseconds", "+%T"]).toOption.isNone
#guard (dateOptions ["-d", "@0", "+%F"]).toOption.map Prod.snd == some "%F"
#guard (dateOptions ["+%1025N"]).toOption.map Prod.snd == some "%1025N"
#guard dateOptions ["-uRrfile", "--rfc-3339", "ns"] = .ok (.reference "file", "%F %T.%N+00:00")
#guard dateOptions ["-f", "-d", "-I"] = .ok (.batch "-d", "%F")
#guard (dateOptions ["--file=-", "-d@1"]).toOption.isNone
#guard (dateOptions ["--rfc-3339=hours"]).toOption.isNone

/-- Restrict relative adjustments to a calendar date without a clock.
After a clock a signed number can denote a time zone instead. -/
def parse (text : String) : Except String UnixTime.Source := do
  if let [base, amount, unit] := wordsOf text then
    if !base.startsWith "@" && !base.contains ':' then
      if let some change := Touch.adjustment (amount ++ " " ++ unit.toLower) then
        let .fixed stamp ← UnixTime.parse base | throw "expected a calendar date"
        return .fixed (← Touch.shiftTime change stamp)
  UnixTime.parse text

#guard match parse "2020-03-01 -1 day" with
  | .ok (.fixed stamp) => stamp.seconds == 1582934400
  | _ => false

/-- An empty input denotes midnight at the start of the current UTC day. -/
def midnight (seconds : Int) : Int := seconds / secondsPerDay * secondsPerDay

theorem midnight_bounds (seconds : Int) :
    midnight seconds ≤ seconds ∧ seconds < midnight seconds + 86400 := by
  unfold midnight secondsPerDay
  omega

#guard midnight (-1) == -86400 && midnight 86399 == 0 && midnight 86400 == 86400

private def display (format : String) (stamp : UnixTime) : IO Unit := do
  let nanos := padLeft 9 '0' (toString stamp.nanos.val)
  IO.println (← IO.ofExcept (formatDate stamp.seconds nanos format))

private def displayText (prog format raw : String) : IO UInt32 := do
  let text := raw.trimAscii.copy
  if text.isEmpty then
    let now ← UnixTime.Source.now.resolve
    IO.println (← IO.ofExcept (formatDate (midnight now.seconds) "000000000" format))
    return exitOk
  match parse text with
  | .ok source =>
    display format (← source.resolve)
    return exitOk
  | .error _ =>
    let quoted := if (← unicodeLocale) then s!"‘{raw}’" else s!"'{raw}'"
    reportError prog s!"invalid date {quoted}"
    return exitFail

private def batch (prog path format : String) : IO UInt32 := do
  let input ← if path == "-" then IO.getStdin else
    try IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk path .read
    catch e =>
      reportFileError prog path e
      return exitFail
  let mut code := exitOk
  repeat
    let line ← input.getLine
    if line.isEmpty then break
    let raw := if line.endsWith "\n" then (line.dropEnd 1).copy else line
    if (← displayText prog format raw) != exitOk then code := exitFail
  return code

def run (prog : String) (args : List String) : IO UInt32 := do
  let (input, format) ← IO.ofExcept (dateOptions args)
  match input with
  | .single text => displayText prog format text
  | .batch path => batch prog path format
  | .reference path =>
    let md ← try (System.FilePath.mk path).metadata catch e =>
      reportFileError prog path e
      return exitFail
    display format (← IO.ofExcept (Touch.fromFileTime md.modified))
    return exitOk

end Date

def runDate : Applet := fun prog =>
  TextApplet.run "date [-u] [-d DATE | -r FILE | -f FILE] [-I[FMT] | -R | --rfc-3339=FMT | +FORMAT]"
    (Date.run prog) prog

/-- Standalone entry point for `date`. -/
abbrev DateApplet := AppletTag "date" runDate

end Lutils
