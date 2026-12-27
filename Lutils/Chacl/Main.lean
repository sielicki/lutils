-- SPDX-License-Identifier: Apache-2.0
/-
Usage: chacl -l FILE... | chacl -R FILE... | chacl ACL FILE...
List access and default ACLs, remove extended access entries, or replace access ACLs.
-/
import Batteries.Data.Except
import Lutils.Shared.Posix

namespace Lutils

open Posix

private inductive AclMode where
  | list
  | remove
  | replace (spec : String)
  deriving DecidableEq

private def checkPaths (before after : List String) : Except String (List String) :=
  if before.all (fun p => !p.startsWith "-" || p == "-") then
    let paths := before ++ after
    if paths = [] then .error "missing file operand" else .ok paths
  else .error "unsupported option"

/-- Every mode gets a nonempty operand list in order. Only paths before `--` need checking. -/
private theorem checkPaths_ok (before after paths : List String)
    (h : checkPaths before after = .ok paths) :
    paths = before ++ after ∧ paths ≠ [] ∧
      ∀ p ∈ before, p.startsWith "-" = false ∨ p = "-" := by
  simp only [checkPaths] at h
  split at h
  next valid =>
    split at h
    · contradiction
    next nonempty =>
      cases h
      exact ⟨rfl, nonempty, by simpa using valid⟩
  · contradiction

private def parseChacl (args : List String) : Except String (AclMode × List String) := do
  let spec :: rest := args | throw "expected -l, -R or an access ACL"
  let mode ← match spec with
    | "-l" => pure AclMode.list
    | "-R" => pure AclMode.remove
    | _ =>
      if spec.isEmpty || spec.startsWith "-" then throw "expected a complete access ACL"
      else pure (AclMode.replace spec)
  let (before, after) := splitDoubleDash rest
  return (mode, ← checkPaths before after)

#guard parseChacl [] = .error "expected -l, -R or an access ACL"
#guard parseChacl ["-R", "file", "--", "file"] = .ok (.remove, ["file", "file"])
#guard parseChacl ["-l", "-", "--", "-R", "--"] = .ok (.list, ["-", "-R", "--"])
#guard parseChacl ["-R", "file", "-l"] = .error "unsupported option"
#guard parseChacl ["-R", "--"] = .error "missing file operand"
#guard parseChacl ["-x", "-y"] = .error "expected a complete access ACL"
#guard parseChacl ["u::rw-,g::r--,o::---", "--", "-f"] =
  .ok (.replace "u::rw-,g::r--,o::---", ["-f"])

-- The mode's group bits reflect the mask, so keep the actual owning-group entry.
private def isBaseEntry (line : String) : Bool :=
  line.startsWith "user::" || line.startsWith "group::" || line.startsWith "other::"

private def baseAcl (lines : List String) : Except String String :=
  let base := lines.filter isBaseEntry
  if base.length == 3 then .ok ("\n".intercalate base)
  else .error "incomplete access ACL"

/-- An extended entry anywhere in the ACL changes neither the replacement nor its validity. -/
private theorem baseAcl_skip (before after : List String) (entry : String)
    (h : isBaseEntry entry = false) :
    baseAcl (before ++ entry :: after) = baseAcl (before ++ after) := by
  have skip : (entry :: after).filter isBaseEntry = after.filter isBaseEntry := by
    rw [List.filter_cons]
    simp [h]
  unfold baseAcl
  rw [List.filter_append, skip, List.filter_append]

#guard baseAcl ["user::rwx", "user:0:r--", "group::r-x", "mask::r--", "other::---"] =
  .ok "user::rwx\ngroup::r-x\nother::---"
#guard baseAcl ["user::rwx", "mask::r--", "other::---"] = .error "incomplete access ACL"

@[extern "lu_chacl_text"] private opaque shortAcl (path : @& String) (isDefault : Bool) : IO String

private def readShortAcl (path : String) (isDefault : Bool) : IO String := do
  try shortAcl path isDefault
  catch e =>
    let kind := if isDefault then "default" else "access"
    invalid s!"cannot get {kind} ACL on '{path}': {describeError e}"

private def listAcls (prog : String) (paths : List String) : IO UInt32 := do
  let mut failed : UInt32 := 0
  for path in paths do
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
  let spec ← IO.ofExcept (baseAcl lines)
  discard (accessAcl path spec)

private def editAcls (prog : String) (paths : List String) (edit : String → IO Unit) : IO UInt32 := do
  for path in paths do
    try edit path
    catch e =>
      reportFileError prog path e
      return exitFail
  return exitOk

def runChacl : Applet := fun prog args => do
  let usage := "chacl -l FILE... | chacl -R FILE... | chacl ACL FILE..."
  if let some code ← handleMetaFlags prog usage (args.take 1) then return code
  match parseChacl args with
  | .error message =>
    reportError prog message
    return exitFail
  | .ok (.list, paths) => listAcls prog paths
  | .ok (.remove, paths) => editAcls prog paths removeExtendedAcl
  | .ok (.replace spec, paths) => editAcls prog paths fun path => discard (accessAcl path spec)

/-- Standalone entry point for `chacl`. -/
abbrev ChaclApplet := AppletTag "chacl" runChacl

end Lutils
