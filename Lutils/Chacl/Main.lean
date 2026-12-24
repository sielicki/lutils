/-
Usage: chacl -l FILE... | chacl -R FILE... | chacl ACL FILE...
List access ACLs, remove extended access entries, or replace access ACLs.
-/
import Lutils.Shared.Posix

namespace Lutils

open Posix

private def removeExtendedAcl (path : String) : IO Unit := do
  let lines := (← accessAcl path "").splitOn "\n"
  -- The mode's group bits reflect the mask, so keep the actual owning-group entry.
  let base := lines.filter fun line =>
    line.startsWith "user::" || line.startsWith "group::" || line.startsWith "other::"
  unless base.length == 3 do invalid "incomplete access ACL"
  discard (accessAcl path ("\n".intercalate base))

def runChacl : Applet := command "chacl -l FILE... | chacl -R FILE... | chacl ACL FILE..." fun args => do
  let spec :: paths := args | invalid "expected -l, -R or an access ACL"
  if spec == "-l" then
    forPaths paths fun path => do
      let lines := (← accessAcl path "").splitOn "\n"
      let body := ",".intercalate (lines.filter (!·.isEmpty))
      IO.println s!"{path} [{body}]"
  else if spec == "-R" then
    forPaths paths removeExtendedAcl
  else
    replaceAcl spec paths

/-- Multicall registration for `chacl`. -/
abbrev ChaclApplet := AppletTag "chacl" runChacl

end Lutils
