-- SPDX-License-Identifier: Apache-2.0
/- Usage: stty [-a|--all|size|echo|-echo|icanon|-icanon] on standard input. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

private def terminalOnStdin (op : String) : IO String := do
  try terminal op
  catch e => invalid s!"'standard input': {describeError e}"

def runStty : Applet := command "stty [-a|--all|size|echo|-echo|icanon|-icanon]" fun args => do
  match args with
  | [] | ["-a"] | ["--all"] => IO.println (← terminalOnStdin "flags")
  | ["size"] => IO.println (← terminalOnStdin "size")
  | ["echo"] => discard (terminalOnStdin "echo")
  | ["-echo"] => discard (terminalOnStdin "-echo")
  | ["icanon"] => discard (terminalOnStdin "icanon")
  | ["-icanon"] => discard (terminalOnStdin "-icanon")
  | _ => invalid "unsupported terminal setting"

/-- Standalone entry point for `stty`. -/
abbrev SttyApplet := AppletTag "stty" runStty

end Lutils
