/-
Usage: ctrlaltdel [hard|soft]
       ctrlaltdel -h|--help|-V|--version
With no mode, print the current Ctrl-Alt-Del setting.
-/
import Lutils.Shared.Posix

namespace Lutils

open Posix

private def ctrlaltdelUsage := "ctrlaltdel [hard|soft]\n       ctrlaltdel -h|--help|-V|--version"

private def ctrlaltdelMode (args : List String) : IO Unit := do
  let file := "/proc/sys/kernel/ctrl-alt-del"
  match args with
  | [] =>
      let value := (← IO.FS.readFile file).trimAscii
      IO.println (if value == "0".toSlice then "soft" else "hard")
  | ["hard"] => IO.FS.writeFile file "1\n"
  | ["soft"] => IO.FS.writeFile file "0\n"
  | [mode] => invalid s!"unknown argument: {mode}"
  | _ => invalid "expected hard or soft"

def runCtrlaltdel : Applet := fun prog args => do
  let (before, _) := splitDoubleDash args
  if let some opt := before.find? (fun a => a.startsWith "-" && a != "-") then
    if opt == "--help" || opt.startsWith "-h" then return ← helpAndExit prog ctrlaltdelUsage
    if opt == "--version" || opt.startsWith "-V" then return ← versionAndExit prog
    if opt.startsWith "--" then
      reportError prog s!"unrecognized option '{opt}'"
    else
      reportError prog s!"invalid option -- '{(opt.drop 1).take 1}'"
    IO.eprintln s!"Try '{prog} --help' for more information."
    return exitFail
  command ctrlaltdelUsage ctrlaltdelMode prog args

/-- Multicall registration for `ctrlaltdel`. -/
abbrev CtrlaltdelApplet := AppletTag "ctrlaltdel" runCtrlaltdel

end Lutils
