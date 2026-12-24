/- stty utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runStty : Applet := command "stty [-a|size|echo|-echo]" fun args => do
  match args with
  | [] | ["-a"] | ["--all"] => IO.println (← terminal "flags")
  | ["size"] => IO.println (← terminal "size")
  | ["echo"] => discard (terminal "echo")
  | ["-echo"] => discard (terminal "-echo")
  | _ => invalid "unsupported terminal setting"

/-- Multicall registration for `stty`. -/
abbrev SttyApplet := AppletTag "stty" runStty

end Lutils
