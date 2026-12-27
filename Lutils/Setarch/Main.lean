-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Posix

namespace Lutils

@[extern "lu_setarch_exec"] private opaque archExec
    (compat32 : Bool) (args : @& Array String) : IO Unit

namespace Setarch

structure Command where
  compat32 : Bool
  program : String
  args : List String

/-- Accept only uname emulation modes. All arguments after the program belong to it. -/
def parse (args : List String) : Except String Command := do
  let mode :: rest := args | throw "missing personality"
  let compat32 ← match mode with
    | "linux32" => pure true
    | "linux64" => pure false
    | _ => throw "unknown personality"
  match rest with
  | [] | ["--"] => throw "missing command"
  | "--" :: program :: tail => return ⟨compat32, program, tail⟩
  | program :: tail =>
    if program.startsWith "-" then throw "unsupported option"
    return ⟨compat32, program, tail⟩

/-- The separator passes every argument through, including leading dashes. -/
theorem parse_separator (compat32 : Bool) (program : String) (args : List String) :
    parse ((if compat32 then "linux32" else "linux64") :: "--" :: program :: args) =
      .ok ⟨compat32, program, args⟩ := by
  cases compat32 <;> rfl

example : parse ["linux64", "--"] = .error "missing command" := rfl
example : parse ["unknown", "cmd"] = .error "unknown personality" := rfl
#guard (parse ["linux32", "-R", "cmd"]).toOption.isNone

end Setarch

def runSetarch : Applet := Posix.command "setarch linux32|linux64 [--] COMMAND [ARG]..." fun args => do
  let command ← IO.ofExcept (Setarch.parse args)
  archExec command.compat32 (command.program :: command.args).toArray

abbrev SetarchApplet := AppletTag "setarch" runSetarch

end Lutils
