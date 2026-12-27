-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Envdir

namespace Lutils

namespace Chpst

structure Command where
  directory : Option String
  newSession : Bool
  program : String
  args : List String

/-- Finish validating the wrapper flags before reading any environment files. -/
def parse (args : List String) (directory : Option String := none)
    (newSession : Bool := false) : Except String Command := do
  match args with
  | [] | ["--"] => throw "missing command"
  | "--" :: program :: tail => return ⟨directory, newSession, program, tail⟩
  | "-P" :: tail => parse tail directory true
  | "-e" :: dir :: tail => parse tail (some dir) newSession
  | arg :: tail =>
    if arg.startsWith "-e" && arg.length > 2 then
      return ← parse tail (some (arg.drop 2).copy) newSession
    if arg.startsWith "-" then throw s!"unsupported or incomplete option: {arg}"
    return ⟨directory, newSession, arg, tail⟩

/-- Setting a new directory overrides the earlier one without losing -P or child flags. -/
theorem parse_last_directory (first second program : String) (args : List String) :
    parse ("-e" :: first :: "-P" :: "-e" :: second :: "--" :: program :: args) =
      .ok ⟨some second, true, program, args⟩ := rfl

example : parse ["-P", "--"] = .error "missing command" := rfl
#guard (parse ["-e", "env", "-u", "root", "cmd"]).toOption.isNone
#guard ((parse ["-eenv", "cmd", "-P"]).toOption.bind (·.directory)) == some "env"

end Chpst

def runChpst : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "chpst [-P] [-e DIR] COMMAND [ARG]..." (args.take 1) then
    return code
  match Chpst.parse args with
  | .error message =>
    reportError prog message
    return exitFail
  | .ok command =>
    launchWithEnvdir prog command.directory command.newSession command.program command.args

abbrev ChpstApplet := AppletTag "chpst" runChpst

end Lutils
