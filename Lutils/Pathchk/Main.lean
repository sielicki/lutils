-- SPDX-License-Identifier: Apache-2.0
/- pathchk utility implementation. -/
import Lutils.Shared.TextApplet
import Lutils.Shared.Link

namespace Lutils

private def pathProblem (path : String) (portable strict : Bool) : IO (Option String) := do
  if (portable || strict) && path.isEmpty then return some "empty file name"
  -- GNU checks the entire name for leading hyphens and invalid characters before lengths.
  if strict && (path.startsWith "-" || path.contains "/-") then
    return some s!"leading '-' in a component of file name '{path}'"
  if portable then
    for c in path.toList do
      unless c.isAlphanum || c == '/' || c == '_' || c == '-' || c == '.' do
        return some s!"non-portable character {← linkQuote (String.singleton c)} in file name '{path}'"
  let limit := if portable then 255 else 4095
  if path.utf8ByteSize > limit then
    return some s!"limit {limit} exceeded by length {path.utf8ByteSize} of file name '{path}'"
  let maxName := if portable then 14 else 255
  for component in path.splitOn "/" do
    if component.utf8ByteSize > maxName then
      return some s!"limit {maxName} exceeded by length {component.utf8ByteSize} of file name component {← linkQuote component}"
  return none

def runPathchk : Applet := fun prog args =>
  TextApplet.run "pathchk [-p] [-P] NAME..." (fun argv => do
    let opts ← TextApplet.parse argv ["-p", "-P", "--portability"] []
    if opts.operands.isEmpty then throw (IO.userError "missing operand")
    let portable := opts.has "-p" || opts.has "--portability"
    let strict := opts.has "-P" || opts.has "--portability"
    let mut status := exitOk
    for path in opts.operands do
      if let some problem ← pathProblem path portable strict then
        reportError prog problem
        status := exitFail
    return status) prog args

/-- Standalone entry point for `pathchk`. -/
abbrev PathchkApplet := AppletTag "pathchk" runPathchk

end Lutils
