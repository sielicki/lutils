-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.ProofGuard
import Lutils.Shared.Acl
import Lutils.Shared.Cli

namespace Lutils
namespace Setfacl

open Acl

private inductive Action where
  | removeAll
  | removeDefault
  | modify (spec : String)
  | replace (spec : String)
  | fromFile (source : String)
  deriving DecidableEq

private structure Request where
  action : Action
  paths : List String
  defaults : Bool := false
  noMask : Bool := false
  testOnly : Bool := false
  deriving DecidableEq

open scoped TextApplet in
private def parseArgs (args : List String) : Except String Request := do
  let opts ← cli% args ["-b", "--remove-all", "-k", "--remove-default", "--test",
    "-n", "--no-mask", "-d", "--default", "-m" : required, "--modify" : required,
    "-dm" : required, "-nm" : required, "--set" : required, "--set-file" : required]
  if opts.operands.isEmpty then throw "missing file operand"
  let all := opts.has "-b" || opts.has "--remove-all"
  let clear := opts.has "-k" || opts.has "--remove-default"
  let defaults := opts.has "-d" || opts.has "--default" || opts.options.any (·.1 == "-dm")
  let noMask := opts.has "-n" || opts.has "--no-mask" || opts.options.any (·.1 == "-nm")
  -- -b clears both lists. Do not silently broaden a default-only request.
  if all && defaults then throw "cannot combine --default and --remove-all"
  let action ← match opts.options with
    | [] =>
      if all then pure Action.removeAll
      else if clear then pure Action.removeDefault
      else throw "missing ACL"
    | [(flag, spec)] => do
      if all || clear then throw "conflicting ACL operations"
      match flag with
      | "--set-file" => pure (Action.fromFile spec)
      | "--set" => pure (Action.replace spec)
      | _ =>
        if opts.operands.contains "-" then throw "file lists from stdin are unsupported"
        if spec.isEmpty || spec.contains '#' || spec.endsWith "," then
          throw "invalid ACL modification"
        pure (Action.modify spec)
    | _ => throw "expected one ACL operation"
  return {action, paths := opts.operands, defaults, noMask, testOnly := opts.has "--test"}

#guard parseArgs ["--test", "-n", "-mu:12345:r", "--", "-file"] =
  .ok {action := .modify "u:12345:r", paths := ["-file"], testOnly := true, noMask := true}
#guard parseArgs ["-dm", "u::rwx", "dir"] =
  .ok {action := .modify "u::rwx", paths := ["dir"], defaults := true}
#guard (parseArgs ["-k"]).toOption.isNone
#guard (parseArgs ["-d", "-b", "dir"]).toOption.isNone

private structure Changes (α : Type) where
  access : List (Entry α) := []
  defaults : List (Entry α) := []
  deriving DecidableEq

-- Keep the default marker outside the shared single-ACL parser. It has
-- no meaning to callers such as chacl that accept only an access ACL.
private def parseChanges (spec : String) (promote : Bool) : Except String (Changes String) := do
  if spec.contains '\x00' then throw "unexpected NUL in ACL"
  let mut access := []
  let mut defaults := []
  for line in spec.splitOn "\n" do
    let text := ((line.splitOn "#").headD "").trimAscii.copy
    if text.isEmpty then continue
    for raw in text.splitOn "," do
      let item := raw.trimAscii.copy
      let marker := if item.startsWith "default:" then 8 else if item.startsWith "d:" then 2 else 0
      let some [entry] := Acl.parse (item.drop marker).copy | throw "Invalid argument"
      if marker != 0 || promote then defaults := entry :: defaults
      else access := entry :: access
  if access.isEmpty && defaults.isEmpty then throw "missing ACL"
  return ⟨access.reverse, defaults.reverse⟩

#guard parseChanges "u::rw-,d:g::r-x,default:user:123:r" false =
  .ok ⟨[⟨.owner, 6⟩], [⟨.owningGroup, 5⟩, ⟨.user "123", 4⟩]⟩
#guard parseChanges "user::rw-\ngroup::r-x # comment" true =
  .ok ⟨[], [⟨.owner, 6⟩, ⟨.owningGroup, 5⟩]⟩

private def resolveChanges (req : Request) : IO (Changes Nat) := do
  let source? ← match req.action with
    | .removeAll | .removeDefault => pure none
    | .modify text | .replace text => pure (some text)
    | .fromFile source => do
      let some text := String.fromUTF8? (← readOperandBytes source)
        | Posix.invalid "invalid UTF-8 in ACL file"
      pure (some text)
  let some spec := source? | return {}
  let edits ← IO.ofExcept (parseChanges spec req.defaults)
  return ⟨← edits.access.mapM (mapQualifierM Acl.resolve),
    ← edits.defaults.mapM (mapQualifierM Acl.resolve)⟩

private def bitsOf (entries : Entries) (tag : Tag Nat) : Option Nat :=
  (entries.find? (·.tag == tag)).map (·.bits)

-- Removing a mask must not enable previously hidden group permissions.
private def removeAll (entries : Entries) : Entries :=
  let mask := (bitsOf entries .mask).getD 7
  entries.filterMap fun e =>
    match e.tag with
    | .owner | .other => some e
    | .owningGroup => some {e with bits := e.bits &&& mask}
    | _ => none

private theorem removeAll_masked (entries : Entries) (bits bit : Nat)
    (kept : ⟨.owningGroup, bits⟩ ∈ removeAll entries)
    (denied : ((bitsOf entries .mask).getD 7).testBit bit = false) :
    bits.testBit bit = false := by
  unfold removeAll at kept
  obtain ⟨⟨tag, old⟩, _, h⟩ := List.mem_filterMap.mp kept
  cases tag <;> simp at h
  subst bits
  simp [denied]

#guard_proofs removeAll_masked

-- With -n a new extended ACL gets the owning group's permissions as
-- its initial mask. Preserve existing and explicitly supplied masks.
private def patch (current changes : Entries) (noMask : Bool) : Entries :=
  let updated := Acl.modify current changes
  if noMask && (bitsOf changes .mask).isNone then
    let mask := (bitsOf current .mask).getD ((bitsOf updated .owningGroup).getD 0)
    updated.map fun e => if e.tag == .mask then {e with bits := mask} else e
  else updated

private def check (entries : Entries) : Except String Entries := do
  let some sorted := canonical entries | throw "Invalid argument"
  return sorted

private def plan (req : Request) (edits : Changes Nat) (access defaults : Entries) :
    Except String (Entries × Entries) := do
  match req.action with
  | .removeAll => return (removeAll access, [])
  | .removeDefault => return (access, [])
  | _ => pure ()
  let replace := match req.action with
    | .modify _ => false
    | _ => true
  let access ←
    if edits.access.isEmpty then pure access
    else if replace then check edits.access
    else check (patch access edits.access req.noMask)
  if edits.defaults.isEmpty then return (access, defaults)
  -- A new default ACL inherits only the three base entries, including
  -- any access changes made in this same operation.
  let base := if replace || defaults.isEmpty then access.filter (·.tag.base) else defaults
  let defaults ← check (patch base edits.defaults req.noMask)
  return (access, defaults)

private def masked : Entries :=
  [⟨.owner, 6⟩, ⟨.user 12345, 7⟩, ⟨.owningGroup, 5⟩, ⟨.mask, 4⟩, ⟨.other, 0⟩]

#guard removeAll masked = fromMode 0o640
#guard bitsOf (patch masked [⟨.user 12345, 6⟩] true) .mask = some 4
#guard bitsOf (patch (fromMode 0o640) [⟨.user 12345, 7⟩] true) .mask = some 4
#guard bitsOf (patch masked [⟨.mask, 1⟩] true) .mask = some 1

private def preview (isDefault : Bool) : Option Entries → IO String
  | none => pure "*"
  | some entries => do
    let names ← entries.mapM (mapQualifierM Acl.displayName)
    let marker := if isDefault then "d:" else ""
    return ",".intercalate (names.map fun e => marker ++ render true [e])

def run (args : List String) : IO Unit := do
  let req ← IO.ofExcept (parseArgs args)
  let changes ← resolveChanges req
  let includeDefaults := match req.action with
    | .removeAll | .removeDefault => true
    | _ => !changes.defaults.isEmpty
  for path in req.paths do
    try
      let (access, defaults) ← Acl.updateAcls path includeDefaults req.testOnly (plan req changes)
      if req.testOnly then
        IO.println s!"{path}: {← preview false access},{← preview true defaults}"
    catch e => Posix.invalid s!"{path}: {describeError e}"

end Setfacl

def runSetfacl : Applet :=
  Posix.command "setfacl [--test] (-b | -k | [-n] [-d] (-m ACL | --set=ACL | --set-file=SOURCE)) FILE..."
    Setfacl.run

/-- Standalone entry point for `setfacl`. -/
abbrev SetfaclApplet := AppletTag "setfacl" runSetfacl

end Lutils
