/- pr utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

def runPr : Applet := TextApplet.run "pr [-t] [-n] [-d] [-h TITLE] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-t", "-d", "-n", "-f"] ["-h", "-l"]
  let height ← TextApplet.natural (opts.get "-l" "66")
  if height == 0 || height > 1048576 then throw (IO.userError "invalid page length")
  let headers := !(opts.has "-t") && height > 10
  let capacity := if headers then height - 10 else height
  for file in operandsOrStdin opts.operands do
    let title := opts.get "-h" (if file == "-" then "" else file)
    let mut number := 1
    let mut page := 1
    let mut row := 0
    for line in (linesOf (← readOperandText file)).1 do
      if row == 0 && headers then putStr s!"\n\n{title}  Page {page}\n\n\n"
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

/-- Multicall registration for `pr`. -/
abbrev PrApplet := AppletTag "pr" runPr

end Lutils
