/- ctrlaltdel utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runCtrlaltdel : Applet := command "ctrlaltdel [hard|soft]" fun args => do
  let file := "/proc/sys/kernel/ctrl-alt-del"
  match args with
  | [] =>
      let value := (← IO.FS.readFile file).trimAscii
      IO.println (if value == "0".toSlice then "soft" else "hard")
  | ["hard"] => IO.FS.writeFile file "1\n"
  | ["soft"] => IO.FS.writeFile file "0\n"
  | _ => invalid "expected hard or soft"

/-- Multicall registration for `ctrlaltdel`. -/
abbrev CtrlaltdelApplet := AppletTag "ctrlaltdel" runCtrlaltdel

end Lutils
