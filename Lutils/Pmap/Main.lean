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

/-- List mappings for each PID or self. Use -q or --quiet to omit each mapped size total. -/
def runPmap : Applet := linuxApplet "pmap [-q|--quiet] PID|self..." fun args => do
  let (flags, pids) := args.partition fun arg => arg == "-q" || arg == "--quiet"
  if pids.isEmpty then usageError
  for arg in pids do
    let pid ← if arg == "self" then pure (← IO.Process.getPID).toNat else number arg
    let name ← textAt s!"/proc/{pid}/comm"
    let maps ← rows s!"/proc/{pid}/maps"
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
  return exitOk

abbrev PmapApplet := AppletTag "pmap" runPmap

end Lutils
