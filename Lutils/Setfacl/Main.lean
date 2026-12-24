/- setfacl (--set=ACL | --set-file=SOURCE) FILE...
   Replace complete access ACLs. Use SOURCE "-" to read from standard input. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

private def replaceAclFromFile (source : String) (paths : List String) : IO Unit := do
  if paths.isEmpty || paths == ["--"] then invalid "missing file operand"
  let some contents := String.fromUTF8? (← readOperandBytes source)
    | invalid "invalid UTF-8 in ACL file"
  if contents.contains '\x00' then invalid "unexpected NUL in ACL file"
  -- Ignore getfacl headers and trailing effective-permission comments.
  let entries := (linesOf contents).1.map fun line =>
    ((line.splitOn "#").headD "").trimAscii.copy
  replaceAcl (",".intercalate (entries.filter (!·.isEmpty))) paths

def runSetfacl : Applet := command "setfacl (--set=ACL | --set-file=SOURCE) FILE..." fun args => do
  match args with
  | "--set" :: spec :: paths => replaceAcl spec paths
  | "--set-file" :: source :: paths => replaceAclFromFile source paths
  | flag :: paths =>
      if flag.startsWith "--set-file=" then
        replaceAclFromFile (flag.drop 11).toString paths
      else if flag.startsWith "--set=" then
        replaceAcl (flag.drop 6).toString paths
      else
        invalid "expected --set=ACL or --set-file=SOURCE"
  | _ => invalid "missing ACL"

/-- Multicall registration for `setfacl`. -/
abbrev SetfaclApplet := AppletTag "setfacl" runSetfacl

end Lutils
