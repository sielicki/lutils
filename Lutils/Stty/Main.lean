-- SPDX-License-Identifier: Apache-2.0
/- Usage: stty [-a|--all|size|echo|-echo|icanon|-icanon] on standard input. -/
import Lutils.Shared.Posix
import Lutils.Shared.Terminal

namespace Lutils
namespace Stty

open Terminal (Flag)

inductive Request where
  | flags
  | size
  | set (flag : Flag) (enable : Bool)
  deriving BEq

def parse : List String → Except String Request
  | [] | ["-a"] | ["--all"] => .ok .flags
  | ["size"] => .ok .size
  | ["echo"] => .ok (.set .echo true)
  | ["-echo"] => .ok (.set .echo false)
  | ["icanon"] => .ok (.set .icanon true)
  | ["-icanon"] => .ok (.set .icanon false)
  | _ => .error "unsupported terminal setting"

def formatFlags (enabled : Array Flag) : String :=
  let fields : List (Flag × String) :=
    [(.echo, "echo"), (.icanon, "icanon"), (.isig, "isig"), (.ixon, "ixon"), (.opost, "opost")]
  " ".intercalate (fields.map fun (flag, name) => if enabled.contains flag then name else "-" ++ name)

#guard (parse ["-icanon"]).toOption == some (.set .icanon false)
#guard (parse ["size", "echo"]).toOption.isNone
#guard formatFlags #[.icanon, .isig, .opost, .tostop] == "-echo icanon isig -ixon opost"

private def onStdin {α : Type} (action : IO α) : IO α := do
  try action
  catch e => Posix.invalid s!"'standard input': {describeError e}"

end Stty

def runStty : Applet := Posix.command "stty [-a|--all|size|echo|-echo|icanon|-icanon]" fun args => do
  match ← IO.ofExcept (Stty.parse args) with
  | .flags => IO.println (Stty.formatFlags (← Stty.onStdin Terminal.flags))
  | .size =>
    let (rows, columns) ← Stty.onStdin Terminal.size
    IO.println s!"{rows} {columns}"
  | .set flag true => Stty.onStdin (Terminal.updateFlags #[flag] #[])
  | .set flag false => Stty.onStdin (Terminal.updateFlags #[] #[flag])

/-- Standalone entry point for `stty`. -/
abbrev SttyApplet := AppletTag "stty" runStty

end Lutils
