-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextArgs

namespace Lutils.TextApplet

declare_syntax_cat cliOption
syntax str (":" ident)? : cliOption

/-- Declare each spelling once. A bare name is a flag. A required value may
be attached or separate. An optional value must use the attached form.
Expand to the existing pure parser so there is no runtime schema to build. -/
scoped macro "cli% " args:term:max " [" opts:cliOption,* "]" : term => do
  let mut flags : Array Lean.StrLit := #[]
  let mut values : Array Lean.StrLit := #[]
  let mut seen : Array String := #[]
  for opt in opts.getElems do
    let `(cliOption| $key:str $[: $kind:ident]?) := opt
      | Lean.Macro.throwUnsupported
    let name := key.getString
    unless name.startsWith "-" && name != "-" && name != "--" do
      Lean.Macro.throwErrorAt key "expected an option name"
    if seen.contains name then
      Lean.Macro.throwErrorAt key s!"duplicate option '{name}'"
    seen := seen.push name
    match kind with
    | none => flags := flags.push key
    | some mode =>
      if mode.getId == `optional then
        flags := flags.push key
      else if mode.getId != `required then
        Lean.Macro.throwErrorAt mode "expected 'required' or 'optional'"
      values := values.push key
  `(parseArgs $args [$flags,*] [$values,*])

/-- An optional long option never consumes a separate operand as its value. -/
theorem cli_optional_operand (file : String) :
    (cli% ["--show", "--", file] ["--show" : optional]) =
      .ok { flags := ["--show"], operands := [file] } := by
  rfl

#guard ((cli% ["--show=SIZE", "-n4"] ["--show" : optional, "-n" : required]).toOption.map
  (fun opts => (opts.get "--show" "", opts.get "-n" ""))) == some ("SIZE", "4")
#guard (cli% ["--root"] ["--root" : required]).toOption.isNone

/-- error: duplicate option '--show' -/
#guard_msgs in
example := cli% [] ["--show", "--show" : required]

/-- error: expected an option name -/
#guard_msgs in
example := cli% [] ["--"]

/-- error: expected 'required' or 'optional' -/
#guard_msgs in
example := cli% [] ["-n" : requried]

end Lutils.TextApplet
