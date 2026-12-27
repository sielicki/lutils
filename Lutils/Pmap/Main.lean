-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Linux

namespace Lutils

open Linux

private def mapAddress (hex : String) : IO Nat := do
  let mut value := 0
  for c in hex.toList do
    let digit := "0123456789abcdef".toList.idxOf c
    if digit >= 16 then throw (IO.userError "invalid mapping address")
    value := value * 16 + digit
  return value

private def pmapPid (arg : String) : IO Nat := do
  if arg == "self" then return (← IO.Process.getPID).toNat
  let pid ← number arg
  if pid == 0 || pid > 0x7fffffff then usageError
  return pid

private def readProcessMaps (pid : Nat) : IO (Option (String × List String)) := do
  try
    let name ← textAt s!"/proc/{pid}/comm"
    let maps ← rows s!"/proc/{pid}/maps"
    return some (name, maps)
  catch e =>
    if let .noFileOrDirectory .. := e then return none
    throw e

/-- List mappings for each PID or self. Use -q or --quiet to omit each mapped size total. -/
def runPmap : Applet := linuxApplet "pmap [-q|--quiet] PID|self..." fun args => do
  let (flags, operands) := args.partition fun arg => arg == "-q" || arg == "--quiet"
  if operands.isEmpty then usageError
  let pids ← operands.mapM pmapPid
  let mut status := exitOk
  for pid in pids do
    let some (name, maps) ← readProcessMaps pid | do
      -- procps reports missing processes only through the final status.
      status := 42
      continue
    IO.println s!"{pid}: {name}"
    let mut total := 0
    for line in maps do
      IO.println line
      if flags.isEmpty then
        let range := (line.splitOn " ").headD ""
        let [lo, hi] := range.splitOn "-" | throw (IO.userError "invalid mapping range")
        total := total + ((← mapAddress hi) - (← mapAddress lo))
    if flags.isEmpty then
      IO.println s!" total {padLeft 16 ' ' (toString (total / 1024))}K"
  return status

abbrev PmapApplet := AppletTag "pmap" runPmap

end Lutils
