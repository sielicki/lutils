/- last [-f FILE] [-n COUNT | --limit COUNT] prints the newest logins first.
   A count of zero leaves the output unlimited. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

private def lastLimit (raw : String) : IO Nat := do
  let some n := raw.toNat? | invalid "invalid login count"
  if n > 2147483647 then invalid "login count out of range"
  return n

private def lastArgs (args paths : List String) (limit : Nat) : IO (List String × Nat) := do
  match args with
  | [] => return (paths, limit)
  | "-f" :: file :: rest =>
      unless paths.isEmpty do invalid "expected a single login database"
      lastArgs rest [file] limit
  | "-n" :: raw :: rest | "--limit" :: raw :: rest =>
      lastArgs rest paths (← lastLimit raw)
  | arg :: rest =>
      if arg.startsWith "--limit=" then
        lastArgs rest paths (← lastLimit (arg.drop 8).toString)
      else if arg.startsWith "-n" then
        lastArgs rest paths (← lastLimit (arg.drop 2).toString)
      else
        invalid "expected -f FILE or -n COUNT"

def runLast : Applet := command "last [-f FILE] [-n COUNT | --limit COUNT]" fun args => do
  let (paths, limit) ← lastArgs args [] 0
  let rows := (← sessions paths true).reverse
  let selected := if limit == 0 then rows else rows.take limit
  for line in selected do IO.println line

/-- Multicall registration for `last`. -/
abbrev LastApplet := AppletTag "last" runLast

end Lutils
