-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.Linux

namespace Lutils

open Linux

namespace Sysctl

inductive Output where
  | pairs
  | values
  | names
  deriving BEq

structure Query where
  mode : Output
  ignoreMissing : Bool
  keys : List String
  deriving BEq

private def expandShort (arg : String) : List String :=
  if arg.startsWith "-" && arg.length > 2 && arg.toList.tail.all (fun c => "enN".contains c) then
    arg.toList.tail.map fun c => s!"-{c}"
  else [arg]

open scoped TextApplet in
def parse (args : List String) : Option Query := do
  let (before, rest) := args.span (· != "--")
  let opts ← (cli% (before.flatMap expandShort ++ rest)
    ["-e", "--ignore", "-n", "--values", "-N", "--names"]).toOption
  guard (!opts.operands.isEmpty)
  let mode := if opts.has "-N" || opts.has "--names" then Output.names
    else if opts.has "-n" || opts.has "--values" then Output.values
    else Output.pairs
  return ⟨mode, opts.has "-e" || opts.has "--ignore", opts.operands⟩

private def keyChar (c : Char) : Bool := c.isAlphanum || "._-/".toList.contains c

def keyPath? (key : String) : Option String :=
  let path := key.replace "." "/"
  if (!key.startsWith "-" && key.toList.all keyChar) && (path.splitOn "/").all (· != "") then
    some path
  else none

/-- Even with --ignore, only individual keys without assignments reach procfs. -/
theorem keyPath_valid {key path : String} (h : keyPath? key = some path) :
    '=' ∉ key.toList ∧ ∀ part ∈ path.splitOn "/", part ≠ "" := by
  dsimp only [keyPath?] at h
  split at h
  · rename_i valid
    cases h
    simp only [Bool.and_eq_true] at valid
    refine ⟨fun mem => ?_, ?_⟩
    · exact (by decide : keyChar '=' ≠ true) (List.all_eq_true.mp valid.1.2 _ mem)
    · simpa using valid.2
  · contradiction

#guard parse ["-en", "missing.option", "kernel.ostype"] ==
  some ⟨.values, true, ["missing.option", "kernel.ostype"]⟩
#guard parse ["--names", "--", "-e"] == some ⟨.names, false, ["-e"]⟩
#guard (parse ["--ignore"]).isNone
#guard (keyPath? "kernel.ostype=other").isNone
#guard (keyPath? "kernel/../ostype").isNone

end Sysctl

private def readSysctl (mode : Sysctl.Output) (file name : String) : IO String := do
  match mode with
  | .names =>
      unless (← (System.FilePath.mk file).metadata).type == .file do usageError
      return name
  | .values => textAt file
  | .pairs => return s!"{name} = {← textAt file}"

/-- Read individual keys without changing kernel settings. -/
def runSysctl : Applet := linuxApplet
    "sysctl [-e|--ignore] [-n|--values|-N|--names] KEY..." fun args => do
  let some query := Sysctl.parse args | usageError
  let mut status := exitOk
  for key in query.keys do
    let some path := Sysctl.keyPath? key | usageError
    let file := "/proc/sys/" ++ path
    match ← (readSysctl query.mode file (path.replace "/" ".")).toBaseIO with
    | .ok line => IO.println line
    | .error (.noFileOrDirectory ..) =>
        unless query.ignoreMissing do
          reportError "sysctl" s!"cannot stat {file}: No such file or directory"
          status := status + 1
    | .error e => throw e
  return status

abbrev SysctlApplet := AppletTag "sysctl" runSysctl

end Lutils
