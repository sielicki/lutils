/- Usage: stty [-a|--all|size|echo|-echo|icanon|-icanon] on standard input. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runStty : Applet := command "stty [-a|--all|size|echo|-echo|icanon|-icanon]" fun args => do
  match args with
  | [] | ["-a"] | ["--all"] => IO.println (← terminal "flags")
  | ["size"] => IO.println (← terminal "size")
  | ["echo"] => discard (terminal "echo")
  | ["-echo"] => discard (terminal "-echo")
  | ["icanon"] => discard (terminal "icanon")
  | ["-icanon"] => discard (terminal "-icanon")
  | _ => invalid "unsupported terminal setting"

/-- Multicall registration for `stty`. -/
abbrev SttyApplet := AppletTag "stty" runStty

end Lutils
