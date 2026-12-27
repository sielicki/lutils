-- SPDX-License-Identifier: Apache-2.0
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
    if opt.startsWith "-h" then return ← helpAndExit prog ctrlaltdelUsage
    if opt.startsWith "-V" then return ← versionAndExit prog
    if opt.startsWith "--" then
      let name := (opt.splitOn "=").headD opt
      match ["--version", "--help"].filter (·.startsWith name) with
      | [] => reportError prog s!"unrecognized option '{opt}'"
      | [full] =>
          if name != opt then
            reportError prog s!"option '{full}' doesn't allow an argument"
          else if full == "--help" then
            return ← helpAndExit prog ctrlaltdelUsage
          else
            return ← versionAndExit prog
      | choices =>
          let names := " ".intercalate (choices.map fun s => s!"'{s}'")
          reportError prog s!"option '{opt}' is ambiguous; possibilities: {names}"
    else
      reportError prog s!"invalid option -- '{(opt.drop 1).take 1}'"
    IO.eprintln s!"Try '{prog} --help' for more information."
    return exitFail
  command ctrlaltdelUsage ctrlaltdelMode prog args

/-- Standalone entry point for `ctrlaltdel`. -/
abbrev CtrlaltdelApplet := AppletTag "ctrlaltdel" runCtrlaltdel

end Lutils
