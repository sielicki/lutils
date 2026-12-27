-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.Tar

private def allowedChar (c : Char) : Bool :=
  c != '\\' && 32 ≤ c.toNat && (c.toNat < 127 || 160 ≤ c.toNat)

/-- Symlinks keep the spelling from the archive, including relative prefixes. -/
structure NameText where
  text : String
  relative : text.startsWith "/" = false
  valid : text.toList.all allowedChar

theorem NameText.no_nul (name : NameText) : '\x00' ∉ name.text.toList := by
  intro h
  exact (by decide : allowedChar '\x00' ≠ true) (List.all_eq_true.mp name.valid _ h)

def checkName (name : String) : Except String NameText := do
  if name.isEmpty then throw "unsafe tar member name"
  if h : name.startsWith "/" = false then
    if ok : name.toList.all allowedChar then return ⟨name, h, ok⟩
  throw "unsafe tar member name"

private def components (name : NameText) : List String :=
  (name.text.splitOn "/").filter fun part => part != "." && !part.isEmpty

/-- Check traversal before discarding any components. A leading "./" counts
toward the strip count, but repeated separators do not. -/
def memberParts (name : NameText) (strip : Nat := 0) : Except String (List String) :=
  let parts := name.text.splitOn "/"
  if parts.contains ".." then .error "unsafe parent traversal"
  else .ok (((parts.filter (· != "")).drop strip).filter (· != "."))

/-- No strip count can hide a parent traversal in the input. -/
theorem memberParts_safe (name : NameText) (strip : Nat) :
    (memberParts name strip).toOption.isSome = true ↔ ".." ∉ name.text.splitOn "/" := by
  simp only [memberParts]
  split <;> simp_all [Except.toOption]

def validParts (parts : List String) : Bool :=
  !parts.isEmpty && parts.all fun part =>
    part != "" && part != "." && part != ".." && !part.contains '/' && !part.contains '\x00'

/-- Each native descriptor lookup receives exactly one relative component. -/
theorem validParts_iff (parts : List String) :
    validParts parts = true ↔ parts ≠ [] ∧ ∀ part ∈ parts,
      part ≠ "" ∧ part ≠ "." ∧ part ≠ ".." ∧
      part.contains '/' = false ∧ part.contains '\x00' = false := by
  simp [validParts, and_assoc]

structure MemberPath where
  parts : List String
  valid : validParts parts

/-- A directory entry for the extraction root has no leaf to create. -/
def strippedPath (name : String) (strip : Nat) : Except String (Option MemberPath) := do
  let parts ← memberParts (← checkName name) strip
  if parts.isEmpty then return none
  if h : validParts parts then return some ⟨parts, h⟩
  throw "unsafe tar member name"

def memberPath (name : String) : Except String (Option MemberPath) :=
  strippedPath name 0

/-- Do not duplicate a requested top-level directory already present in a member. -/
def MemberPath.under (path base : MemberPath) : MemberPath :=
  if base.parts.isPrefixOf path.parts then path
  else ⟨base.parts ++ path.parts, by
    have hb := (validParts_iff _).mp base.valid
    have hp := (validParts_iff _).mp path.valid
    apply (validParts_iff _).mpr
    refine ⟨by simp [hb.1], ?_⟩
    intro part h
    exact (List.mem_append.mp h).elim (hb.2 part) (hp.2 part)⟩

/-- Resolve only leading '..' components, before any potential symlink.
A requested top-level directory cannot be traversed upwards. -/
def symlinkTarget (name : MemberPath) (target : NameText) (depth : Nat := 0) :
    Except String (List String) := do
  let base := name.parts.dropLast
  let (up, rest) := (components target).span (· == "..")
  if up.length + depth > base.length then throw "link escapes archive directory"
  if rest.contains ".." then throw "unsafe link target"
  return base.take (base.length - up.length) ++ rest

#guard match strippedPath "./src//dir/item" 2 with
  | .ok (some path) => path.parts == ["dir", "item"]
  | _ => false
#guard (strippedPath "../item" 1).toOption.isNone
#guard (strippedPath "src/../item" 2).toOption.isNone
#guard (strippedPath "src/" 1).toOption.any (·.isNone)

#guard match memberPath "./a//./b/" with
  | .ok (some path) => path.parts == ["a", "b"]
  | _ => false
#guard (memberPath "./").toOption.any (·.isNone)
#guard (memberPath "/outside").toOption.isNone
#guard (memberPath "dir/../outside").toOption.isNone
#guard (memberPath "a\x00hidden/b").toOption.isNone
#guard !validParts ["dir", "x/y"]
#guard !validParts ["dir", "x\x00y"]

#guard match memberPath "dir/link" with
  | .ok (some path) =>
    let resolve := fun s => (checkName s >>= fun text => symlinkTarget path text).toOption
    resolve "../a" == some ["a"] && resolve "../../a" == none &&
      resolve "dir/../a" == none && resolve "../a\x00b" == none
  | _ => false

end Lutils.Tar
