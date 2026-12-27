-- SPDX-License-Identifier: Apache-2.0
/- last [-f FILE | --file FILE] [-n COUNT | --limit COUNT] prints the newest
   logins first. A count of zero leaves the output unlimited. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

private def lastLimit (raw : String) : IO Nat := do
  let some n := raw.toNat? | invalid "invalid login count"
  if n > 2147483647 then invalid "login count out of range"
  return n

private def lastFile (paths : List String) (file : String) : IO (List String) := do
  unless paths.isEmpty do invalid "expected a single login database"
  return [file]

private def lastArgs (args paths : List String) (limit : Nat) : IO (List String × Nat) := do
  match args with
  | [] => return (paths, limit)
  | "-f" :: file :: rest | "--file" :: file :: rest =>
      lastArgs rest (← lastFile paths file) limit
  | "-n" :: raw :: rest | "--limit" :: raw :: rest =>
      lastArgs rest paths (← lastLimit raw)
  | arg :: rest =>
      if ["-f", "--file", "-n", "--limit"].contains arg then
        let msg := if arg.startsWith "--" then
            s!"option '{arg}' requires an argument"
          else
            s!"option requires an argument -- '{arg.drop 1}'"
        invalid s!"{msg}\nTry 'last --help' for more information."
      else if arg.startsWith "--file=" then
        lastArgs rest (← lastFile paths (arg.drop 7).toString) limit
      else if arg.startsWith "-f" then
        lastArgs rest (← lastFile paths (arg.drop 2).toString) limit
      else if arg.startsWith "--limit=" then
        lastArgs rest paths (← lastLimit (arg.drop 8).toString)
      else if arg.startsWith "-n" then
        lastArgs rest paths (← lastLimit (arg.drop 2).toString)
      else
        invalid "expected -f FILE or -n COUNT"

def runLast : Applet := command "last [-f FILE | --file FILE] [-n COUNT | --limit COUNT]" fun args => do
  let (paths, limit) ← lastArgs args [] 0
  let rows ← try sessions paths true catch e =>
    let [file] := paths | throw e
    -- The native reader reports read errors separately from fopen's strerror.
    if let .userError "cannot read login records" := e then
      invalid s!"cannot read {file}"
    invalid s!"cannot open {file}: {describeError e}"
  let rows := rows.reverse
  let selected := if limit == 0 then rows else rows.take limit
  for line in selected do IO.println line

/-- Standalone entry point for `last`. -/
abbrev LastApplet := AppletTag "last" runLast

end Lutils
