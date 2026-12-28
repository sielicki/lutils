-- SPDX-License-Identifier: Apache-2.0
/- pinky lists selected login sessions or long account information. -/
import Lutils.Shared.Ascii
import Lutils.Shared.Posix
import Lutils.Shared.Sessions
import Lutils.Shared.Calendar

namespace Lutils

open Posix

private def pinkyName (gecos : String) : String :=
  let name := gecos.toList.takeWhile (· != ',')
  String.ofList (name.map fun c => if c < ' ' || c == Ascii.Control.del.char then '?' else c)

private def pinkyAccount (a : Account) : String :=
  s!"Login name: {a.name}\nReal name: {a.gecos}\nDirectory: {a.home}\nShell: {a.shell}"

#guard pinkyName "A\tB\x7f,office" == "A?B?"
#guard pinkyName "Zoë,office" == "Zoë"
-- The low bytes of these code points coincide with NUL and DEL.
#guard pinkyName "Āſ,office" == "Āſ"

private def pinkyShortTime : IO Bool := do
  for key in ["LC_ALL", "LC_TIME", "LANG"] do
    let some locale ← IO.getEnv key | continue
    if !locale.isEmpty then return locale == "C" || locale == "POSIX"
  return true

private def pinkyTime (stamp : String) : String := Id.run do
  let [date, clock] := stamp.splitOn " " | return stamp
  let [_, month, day] := date.splitOn "-" | return stamp
  let some m := month.toNat? | return stamp
  let some d := day.toNat? | return stamp
  let monthWidth := 3
  let dayWidth := 2
  let monthAbbrev := ((Calendar.monthName m).take monthWidth).copy
  return monthAbbrev ++ " " ++ padLeft dayWidth ' ' (toString d) ++ " " ++ clock

private def pinkyField (width : Nat) (value : String) : String :=
  value ++ TextApplet.spaces (width - value.length)

def runPinky : Applet := command "pinky [-sfwiq] [--] [USER...] | -l USER..." fun args => do
  let (before, after) := splitDoubleDash args
  let (opts, users) := before.partition fun arg => arg.startsWith "-" && arg != "-"
  let names := users ++ after
  let mut long := false
  let mut heading := true
  let mut fullName := true
  let mut host := true
  let mut idle := true
  for opt in opts do
    if opt.startsWith "--" then
      invalid s!"unrecognized option '{opt}'\nTry 'pinky --help' for more information."
    for c in opt.toList.drop 1 do
      match c with
      | 'l' => long := true
      | 's' => long := false
      | 'f' => heading := false
      | 'w' => fullName := false
      | 'i' | 'q' =>
        fullName := false
        host := false
        if c == 'q' then idle := false
      | _ => invalid s!"invalid option -- '{c}'\nTry 'pinky --help' for more information."
  if long then
    if names.isEmpty then invalid "expected user name"
    for user in names do IO.println (pinkyAccount (← accountInfo user))
    return
  let rows ← sessions [] false
  let shortTime ← pinkyShortTime
  let loginWidth := 8
  let nameWidth := 19
  let ttyWidth := 9
  let idleWidth := 6
  let format := fun (login name tty idleTime stamp remote : String) =>
    pinkyField loginWidth login ++ (if fullName then " " ++ pinkyField nameWidth name else "") ++
    " " ++ pinkyField ttyWidth tty ++ (if idle then " " ++ pinkyField idleWidth idleTime else "") ++
    " " ++ stamp ++ (if host && !remote.isEmpty then " " ++ remote else "")
  if heading then
    let stampWidth := if shortTime then "MMM DD hh:mm".length else "YYYY-MM-DD hh:mm".length
    let stamp := pinkyField stampWidth "When"
    IO.println (format "Login" "Name" " TTY" "Idle" stamp "Where")
  for row in rows do
    let [login, tty, stamp, remote] := row.splitOn "\t" | continue
    if !names.isEmpty && !names.contains login then continue
    let mut name := ""
    if fullName then
      match ← (accountInfo login).toBaseIO with
      | .ok a => name := ((pinkyName a.gecos).take nameWidth).copy
      | .error _ => name := padLeft nameWidth ' ' "???"
    -- The session reader does not supply terminal permissions or idle time.
    let stamp := if shortTime then pinkyTime stamp else stamp
    IO.println (format login name ("?" ++ tty) "?????" stamp remote)

/-- Standalone entry point for `pinky`. -/
abbrev PinkyApplet := AppletTag "pinky" runPinky

end Lutils
