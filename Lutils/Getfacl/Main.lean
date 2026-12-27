-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Acl

namespace Lutils
namespace Getfacl

structure Options where
  access : Bool := false
  defaults : Bool := false
  compact : Bool := false
  absolute : Bool := false
  numeric : Bool := false

def parse (args : List String) : Except String (Options × List String) := do
  let (before, after) := splitDoubleDash args
  let (options, files) := before.partition (fun arg => arg.startsWith "-" && arg != "-")
  let mut opts : Options := {}
  for option in options do
    let flags := match option with
      | "--access" => "a"
      | "--default" => "d"
      | "--omit-header" => "c"
      | "--absolute-names" => "p"
      | "--numeric" => "n"
      | _ => (option.drop 1).copy
    for flag in flags.toList do
      match flag with
      | 'a' => opts := { opts with access := true }
      | 'd' => opts := { opts with defaults := true }
      | 'c' => opts := { opts with compact := true }
      | 'p' => opts := { opts with absolute := true }
      | 'n' => opts := { opts with numeric := true }
      | _ => throw s!"unsupported option '{option}'"
  if files.isEmpty && after.isEmpty then throw "missing file operand"
  if !opts.access && !opts.defaults then opts := { opts with access := true, defaults := true }
  return (opts, files ++ after)

#guard (parse ["-cn", "src"]).toOption.any fun (opts, _) =>
  opts.access && opts.defaults && opts.numeric && opts.compact
#guard (parse ["dir", "--default", "--", "-a"]).toOption.any fun (opts, files) =>
  !opts.access && opts.defaults && files == ["dir", "-a"]
#guard (parse ["--numeric", "-da", "dir"]).toOption.any fun (opts, _) =>
  opts.numeric && opts.access && opts.defaults
#guard (parse ["-d", "--"]).toOption.isNone

/-- Each ACL uses its own effective mask. Only mixed listings need a default prefix. -/
def body (access defaults : List (Acl.Entry String)) : List String :=
  let inherited := Acl.renderLines false defaults
  let lines := if access.isEmpty then inherited else inherited.map ("default:" ++ ·)
  Acl.renderLines false access ++ lines

theorem body_length (access defaults : List (Acl.Entry String)) :
    (body access defaults).length = access.length + defaults.length := by
  dsimp only [body]
  split <;> simp [Acl.renderLines]

#guard_proofs body_length
#guard body [] [⟨.owner, 7⟩] == ["user::rwx"]
#guard body [⟨.mask, 0⟩] [⟨.user "42", 7⟩, ⟨.mask, 4⟩] ==
  ["mask::---", "default:user:42:rwx\t#effective:r--", "default:mask::r--"]

private def displayName (path : String) : String :=
  let name := if path.startsWith "./" then (path.drop 1).copy else path
  let stripped := (name.dropWhile (· == '/')).copy
  if stripped.isEmpty then "." else stripped

-- A file name must stay inside its comment when the listing is read back as an ACL.
private def quotePath (name : String) : String :=
  ((name.replace "\\" "\\\\").replace "\n" "\\012").replace "\r" "\\015"

private def quoteAccount (name : String) : String :=
  ((quotePath name).replace " " "\\040").replace "\t" "\\011"

#guard quotePath "a b\\c\n\r" == "a b\\\\c\\012\\015"
#guard quoteAccount "a b\tc" == "a\\040b\\011c"

def run (args : List String) : IO Unit := do
  let (opts, files) ← IO.ofExcept (parse args)
  let mut warned := false
  for path in files do
    try
      let info ← FileStat.read path true
      let access ← if opts.access then
          Acl.displayEntries path false opts.numeric (some info.mode)
        else pure []
      let defaults ← if opts.defaults && FileStat.kind info.mode == 'd' then
          Acl.displayEntries path true opts.numeric
        else pure []
      if !opts.absolute && path.startsWith "/" && !warned then
        IO.eprintln "getfacl: Removing leading '/' from absolute path names"
        warned := true
      if !opts.compact then
        let name := if opts.absolute then path else displayName path
        let header ← Acl.headerOf info opts.numeric
        IO.println s!"# file: {quotePath name}"
        IO.println s!"# owner: {quoteAccount header.owner}"
        IO.println s!"# group: {quoteAccount header.group}"
        if header.flags != "---" then IO.println s!"# flags: {header.flags}"
      let lines := body access defaults
      if !opts.compact || !lines.isEmpty then IO.println (unlinesOf lines true)
    catch e => Posix.invalid s!"{quotePath path}: {describeError e}"

end Getfacl

def runGetfacl : Applet := Posix.command "getfacl [-acdnp] [--] FILE..." Getfacl.run

/-- Standalone entry point for `getfacl`. -/
abbrev GetfaclApplet := AppletTag "getfacl" runGetfacl

end Lutils
