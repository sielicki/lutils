-- SPDX-License-Identifier: Apache-2.0
/- last [-f FILE | --file FILE] [-n COUNT | --limit COUNT] prints the newest
   logins first. A count of zero leaves the output unlimited. -/
import Batteries.Data.Except
import Lutils.Shared.Posix
import Lutils.Shared.Sessions

namespace Lutils

open Posix

private def lastLimit (raw : String) : Except String Nat := do
  let some n := raw.toNat? | throw "invalid login count"
  if n > Int32.maxValue.toInt.toNat then throw "login count out of range"
  return n

private def lastFile (path : Option String) (file : String) : Except String (Option String) := do
  if path.isSome then throw "expected a single login database"
  return some file

private def lastArgs (args : List String) (path : Option String := none) (limit : Nat := 0) :
    Except String (Option String × Nat) := do
  match args with
  | [] => return (path, limit)
  | "-f" :: file :: rest | "--file" :: file :: rest =>
      lastArgs rest (← lastFile path file) limit
  | "-n" :: raw :: rest | "--limit" :: raw :: rest =>
      lastArgs rest path (← lastLimit raw)
  | arg :: rest =>
      if ["-f", "--file", "-n", "--limit"].contains arg then
        let msg := if arg.startsWith "--" then
            s!"option '{arg}' requires an argument"
          else
            s!"option requires an argument -- '{arg.drop 1}'"
        throw s!"{msg}\nTry 'last --help' for more information."
      else if arg.startsWith "--file=" then
        lastArgs rest (← lastFile path (arg.drop 7).copy) limit
      else if arg.startsWith "-f" then
        lastArgs rest (← lastFile path (arg.drop 2).copy) limit
      else if arg.startsWith "--limit=" then
        lastArgs rest path (← lastLimit (arg.drop 8).copy)
      else if arg.startsWith "-n" then
        lastArgs rest path (← lastLimit (arg.drop 2).copy)
      else
        throw "expected -f FILE or -n COUNT"

#guard lastArgs ["-n2", "--file", "--help", "--limit=0"] = .ok (some "--help", 0)
#guard lastArgs ["-fdb", "--file=other", "-n"] = .error "expected a single login database"
#guard lastArgs ["--limit", "2147483647"] = .ok (none, 2147483647)
#guard lastArgs ["-n2147483648"] = .error "login count out of range"
#guard lastArgs ["--limit=", "-n1"] = .error "invalid login count"

private def lastRows (rows : List String) (limit : Nat) : List String :=
  if limit = 0 then rows.reverse else rows.reverse.take limit

/-- The result contains exactly the requested newest logins, or all available
logins when the limit is zero or exceeds the history length. -/
private theorem lastRows_spec (rows : List String) (limit : Nat) :
    (lastRows rows limit).IsPrefix rows.reverse ∧
      (lastRows rows limit).length = (if limit = 0 then rows.length else min limit rows.length) := by
  constructor
  · unfold lastRows
    split
    · exact ⟨[], List.append_nil _⟩
    · exact ⟨_, List.take_append_drop _ _⟩
  · by_cases h : limit = 0 <;> simp [lastRows, h]

#guard lastRows ["alice", "bob", "carol"] 2 == ["carol", "bob"]
#guard lastRows ["alice", "bob"] 0 == ["bob", "alice"]

def runLast : Applet := command "last [-f FILE | --file FILE] [-n COUNT | --limit COUNT]" fun args => do
  let (path, limit) ← IO.ofExcept (lastArgs args)
  let rows ← try sessions path.toList true catch e =>
    let some file := path | throw e
    -- Keep database read errors distinct from open errors.
    if let .userError "cannot read login records" := e then
      invalid s!"cannot read {file}"
    invalid s!"cannot open {file}: {describeError e}"
  for line in lastRows rows limit do IO.println line

/-- Standalone entry point for `last`. -/
abbrev LastApplet := AppletTag "last" runLast

end Lutils
