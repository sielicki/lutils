-- SPDX-License-Identifier: Apache-2.0
/- Pwd utility implementation. -/
import Lutils.Shared.Common

namespace Lutils

inductive PwdMode where
  | logical
  | physical
  deriving BEq

/-- Preserve a logical spelling only when it resolves to the current directory. -/
private def logicalPwd (cwd : System.FilePath) : IO String := do
  let some pwd ← IO.getEnv "PWD" | return toString cwd
  let path : System.FilePath := pwd
  if !path.isAbsolute || path.components.any (fun part => part == "." || part == "..") then
    return toString cwd
  match ← (IO.FS.realPath path).toBaseIO with
  | .ok resolved => return if resolved == cwd then pwd else toString cwd
  | .error _ => return toString cwd

/-- GNU `pwd` defaults to physical paths unless POSIXLY_CORRECT is set. -/
def runPwd : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "pwd [-LP]" args then return code
  let (opts, pos) := splitDoubleDash args
  let mut mode := if (← IO.getEnv "POSIXLY_CORRECT").isSome then
    PwdMode.logical else PwdMode.physical
  let mut hasOperand := !pos.isEmpty
  for a in opts do
    if a == "-P" || a == "--physical" then
      mode := .physical
    else if a == "-L" || a == "--logical" then
      mode := .logical
    else if a.startsWith "-" && a.length > 1 then
      reportError prog s!"invalid option -- '{a}'"
      IO.eprintln s!"Usage: pwd [-LP]"
      return exitFail
    else
      hasOperand := true
  if hasOperand then
    reportError prog "ignoring non-option arguments"
  try
    let cwd ← IO.Process.getCurrentDir
    let dir ← if mode == .logical then logicalPwd cwd else pure (toString cwd)
    IO.println dir
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `pwd`. -/
abbrev PwdApplet := AppletTag "pwd" runPwd

end Lutils
