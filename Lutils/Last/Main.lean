/- last utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runLast : Applet := command "last [-f FILE]" fun args => do
  let paths ← match args with
    | [] => pure []
    | ["-f", file] => pure [file]
    | _ => invalid "expected -f FILE"
  for line in (← sessions paths true).reverse do IO.println line

/-- Multicall registration for `last`. -/
abbrev LastApplet := AppletTag "last" runLast

end Lutils
