-- SPDX-License-Identifier: Apache-2.0
/- pr utility implementation. -/
import Lutils.Shared.Calendar
import Lutils.Shared.LocalTime

namespace Lutils

@[extern "lu_mtime"] private opaque modificationTime (file : @& String) : IO Int64

private def prTimestamp (file : String) : IO String := do
  let seconds ← if file == "-" then Int.toInt64 <$> Calendar.now else modificationTime file
  return (← LocalTime.ofSeconds seconds).render

private def prHeader (timestamp title : String) (page : Nat) : String :=
  let label := s!"Page {page}"
  -- Split spare columns around the title, keeping both separators on overflow.
  let spare := 72 - timestamp.length - title.length - label.length
  let left := TextApplet.spaces (max 1 (spare / 2))
  let right := TextApplet.spaces (max 1 (spare - spare / 2))
  s!"\n\n{timestamp}{left}{title}{right}{label}\n\n\n"

def runPr : Applet := TextApplet.run "pr [-t] [-n] [-d] [-h TITLE] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-t", "-d", "-n", "-f"] ["-h", "-l"]
  let height ← TextApplet.natural (opts.get "-l" "66")
  if height == 0 || height > 1048576 then throw (IO.userError "invalid page length")
  let headers := !(opts.has "-t") && height > 10
  let capacity := if headers then height - 10 else height
  for file in operandsOrStdin opts.operands do
    let title := opts.get "-h" (if file == "-" then "" else file)
    let timestamp ← if headers then prTimestamp file else pure ""
    let mut number := 1
    let mut page := 1
    let mut row := 0
    for line in (linesOf (← readOperandText file)).1 do
      if row == 0 && headers then putStr (prHeader timestamp title page)
      let label := if opts.has "-n" then padLeft 5 ' ' (toString number) ++ "\t" else ""
      putStr (label ++ line ++ "\n")
      number := number + 1
      row := row + 1
      if opts.has "-d" && row < capacity then
        putStr "\n"
        row := row + 1
      if row == capacity then
        if opts.has "-f" then putStr "\x0c"
        else if headers then putStr "\n\n\n\n\n"
        row := 0
        page := page + 1
    if headers && row > 0 then
      if opts.has "-f" then putStr "\x0c"
      else putStr (String.ofList (List.replicate (capacity - row + 5) '\n'))
  return exitOk

/-- Standalone entry point for `pr`. -/
abbrev PrApplet := AppletTag "pr" runPr

end Lutils
