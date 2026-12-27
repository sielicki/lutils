-- SPDX-License-Identifier: Apache-2.0
/- setfacl (-m ACL | --modify=ACL | --set=ACL | --set-file=SOURCE) FILE...
   Modify or replace access ACLs. Use SOURCE "-" to read from standard input. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

@[extern "lu_modify_access_acl"] private opaque modifyAccessAcl (path spec : @& String) : IO Unit

private def modifyAcl (spec : String) (paths : List String) : IO Unit := do
  if spec.isEmpty || spec.contains '#' || spec.endsWith "," then invalid "invalid ACL modification"
  if paths.contains "-" then invalid "file lists from stdin are unsupported"
  forPaths paths fun path => modifyAccessAcl path spec

private def replaceAclFromFile (source : String) (paths : List String) : IO Unit := do
  if paths.isEmpty || paths == ["--"] then invalid "missing file operand"
  let some contents := String.fromUTF8? (← readOperandBytes source)
    | invalid "invalid UTF-8 in ACL file"
  if contents.contains '\x00' then invalid "unexpected NUL in ACL file"
  -- Ignore getfacl headers and trailing effective-permission comments.
  let entries := (linesOf contents).1.map fun line =>
    ((line.splitOn "#").headD "").trimAscii.copy
  replaceAcl (",".intercalate (entries.filter (!·.isEmpty))) paths

def runSetfacl : Applet := command "setfacl (-m ACL | --modify=ACL | --set=ACL | --set-file=SOURCE) FILE..." fun args => do
  match args with
  | "-m" :: spec :: paths | "--modify" :: spec :: paths => modifyAcl spec paths
  | "--set" :: spec :: paths => replaceAcl spec paths
  | "--set-file" :: source :: paths => replaceAclFromFile source paths
  | flag :: paths =>
      if flag.startsWith "--modify=" then
        modifyAcl (flag.drop 9).toString paths
      else if flag.startsWith "-m" then
        modifyAcl (flag.drop 2).toString paths
      else if flag.startsWith "--set-file=" then
        replaceAclFromFile (flag.drop 11).toString paths
      else if flag.startsWith "--set=" then
        replaceAcl (flag.drop 6).toString paths
      else
        invalid "expected -m ACL, --modify=ACL, --set=ACL or --set-file=SOURCE"
  | _ => invalid "missing ACL"

/-- Standalone entry point for `setfacl`. -/
abbrev SetfaclApplet := AppletTag "setfacl" runSetfacl

end Lutils
