-- SPDX-License-Identifier: Apache-2.0
/- chown utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

-- Inspect a failed operand only to choose a diagnostic. Keep the original
-- chown error and never retry a change after inspecting the path.
private def chownAction (path : System.FilePath) (groupOnly : Bool) : IO String := do
  match ← path.symlinkMetadata.toBaseIO with
  | .error _ => return "cannot access"
  | .ok md =>
      if md.type == .symlink then
        if let .error _ ← path.metadata.toBaseIO then return "cannot dereference"
      return if groupOnly then "changing group of" else "changing ownership of"

def runChown : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "chown OWNER[:GROUP] FILE..." args then return code
  let (before, after) := splitDoubleDash args
  if before.any (fun arg => arg.startsWith "-" && arg != "-") then
    reportError prog "unsupported option"
    return exitFail
  let spec :: paths := before ++ after | do
    reportError prog "missing owner"
    return exitFail
  if paths.isEmpty then
    reportError prog "missing file operand"
    return exitFail
  let (owner, group) ← match spec.splitOn ":" with
    | [name] => pure (name, "")
    | [name, grp] =>
        if grp.isEmpty then
          reportError prog "expected a group after ':'"
          return exitFail
        pure (name, grp)
    | _ =>
        reportError prog "invalid owner"
        return exitFail
  if owner.isEmpty && group.isEmpty then
    reportError prog "missing owner"
    return exitFail
  let mut status := exitOk
  for path in paths do
    match ← (setOwner path owner group).toBaseIO with
    | .ok _ => pure ()
    | .error (.userError "unknown user") =>
        reportError prog s!"invalid user: '{spec}'"
        return exitFail
    | .error (.userError "unknown group") =>
        reportError prog s!"invalid group: '{spec}'"
        return exitFail
    | .error e =>
        let action ← chownAction path owner.isEmpty
        reportError prog s!"{action} '{path}': {describeError e}"
        status := exitFail
  return status

/-- Standalone entry point for `chown`. -/
abbrev ChownApplet := AppletTag "chown" runChown

end Lutils
