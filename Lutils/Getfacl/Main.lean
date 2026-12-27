-- SPDX-License-Identifier: Apache-2.0
/- Usage: getfacl [-a|--access] [-c|--omit-header] [-p|--absolute-names] [--] FILE... -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

private structure AclHeader where
  owner : String
  group : String
  flags : String

@[extern "lu_getfacl_header"] private opaque aclHeader (path : @& String) : IO AclHeader

private def aclDisplayName (path : String) : String :=
  let name := if path.startsWith "./" then (path.drop 1).toString else path
  let stripped := (name.dropWhile (· == '/')).toString
  if stripped.isEmpty then "." else stripped

def runGetfacl : Applet := command "getfacl [-acp] [--] FILE..." fun args => do
  let (before, rest) := args.span (· != "--")
  let (options, files) := before.partition (fun arg => arg.startsWith "-" && arg != "-")
  let mut compact := false
  let mut absolute := false
  for option in options do
    let flags := match option with
      | "--access" => "a"
      | "--omit-header" => "c"
      | "--absolute-names" => "p"
      | _ => (option.drop 1).toString
    for flag in flags.toList do
      match flag with
      | 'a' => pure ()  -- The backend only reads access ACLs.
      | 'c' => compact := true
      | 'p' => absolute := true
      | _ => invalid s!"unsupported option '{option}'"
  let warned ← IO.mkRef false
  forPaths (files ++ rest) fun path => do
    let acl ← accessAcl path ""
    if !absolute && path.startsWith "/" && !(← warned.get) then
      IO.eprintln "getfacl: Removing leading '/' from absolute path names"
      warned.set true
    if !compact then
      let name := if absolute then path else aclDisplayName path
      let header ← aclHeader path
      IO.println s!"# file: {name}"
      IO.println s!"# owner: {header.owner}"
      IO.println s!"# group: {header.group}"
      if header.flags != "---" then IO.println s!"# flags: {header.flags}"
    IO.println acl

/-- Standalone entry point for `getfacl`. -/
abbrev GetfaclApplet := AppletTag "getfacl" runGetfacl

end Lutils
