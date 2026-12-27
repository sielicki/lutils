-- SPDX-License-Identifier: Apache-2.0
/-
Usage: chacl -l FILE... | chacl -R FILE... | chacl ACL FILE...
List access and default ACLs, remove extended access entries, or replace access ACLs.
-/
import Lutils.Shared.Posix

namespace Lutils

open Posix

@[extern "lu_chacl_text"] private opaque shortAcl (path : @& String) (isDefault : Bool) : IO String

private def readShortAcl (path : String) (isDefault : Bool) : IO String := do
  try shortAcl path isDefault
  catch e =>
    let kind := if isDefault then "default" else "access"
    invalid s!"cannot get {kind} ACL on '{path}': {describeError e}"

private def listAcls : Applet := fun prog args => do
  let (before, after) := splitDoubleDash args
  if before.any (fun p => p.startsWith "-" && p != "-") then
    reportError prog "unsupported option"
    return exitFail
  if before.isEmpty && after.isEmpty then
    reportError prog "missing file operand"
    return exitFail
  let mut failed : UInt32 := 0
  for path in before ++ after do
    try
      let access ← readShortAcl path false
      let defaults ← readShortAcl path true
      let body := if defaults.isEmpty then access else s!"{access}/{defaults}"
      IO.println s!"{path} [{body}]"
    catch e =>
      reportError prog (describeError e)
      failed := failed + 1
  return failed

private def removeExtendedAcl (path : String) : IO Unit := do
  let lines := (← accessAcl path "").splitOn "\n"
  -- The mode's group bits reflect the mask, so keep the actual owning-group entry.
  let base := lines.filter fun line =>
    line.startsWith "user::" || line.startsWith "group::" || line.startsWith "other::"
  unless base.length == 3 do invalid "incomplete access ACL"
  discard (accessAcl path ("\n".intercalate base))

private def editAcl : Applet := command "chacl -l FILE... | chacl -R FILE... | chacl ACL FILE..." fun args => do
  let spec :: paths := args | invalid "expected -l, -R or an access ACL"
  if spec == "-R" then
    forPaths paths removeExtendedAcl
  else
    replaceAcl spec paths

def runChacl : Applet := fun prog args =>
  match args with
  | "-l" :: paths => listAcls prog paths
  | _ => editAcl prog args

/-- Standalone entry point for `chacl`. -/
abbrev ChaclApplet := AppletTag "chacl" runChacl

end Lutils
