/- shuf utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

def runShuf : Applet := TextApplet.run "shuf [-e] [-n COUNT] [FILE]" fun args => do
  let opts ← TextApplet.parse args ["-e", "--echo"] ["-n", "--head-count"]
  let mut lines ← if opts.has "-e" || opts.has "--echo" then pure opts.operands.toArray
    else do
      if opts.operands.length > 1 then throw (IO.userError "extra operand")
      pure (linesOf (← TextApplet.readText opts.operands)).1.toArray
  let n ← TextApplet.natural (opts.get "-n" (opts.get "--head-count" (toString lines.size)))
  for i in [:min n lines.size] do
    let j ← IO.rand i (lines.size - 1)
    lines := lines.swapIfInBounds i j
    if h : i < lines.size then putStr (lines[i] ++ "\n")
  return exitOk

/-- Multicall registration for `shuf`. -/
abbrev ShufApplet := AppletTag "shuf" runShuf

end Lutils
