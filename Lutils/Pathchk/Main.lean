/- pathchk utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

private def pathProblem (path : String) (portable strict : Bool) : Option String := Id.run do
  if strict && path.isEmpty then return some "empty file name"
  let limit := if portable then 255 else 4095
  if path.utf8ByteSize > limit then return some s!"path exceeds {limit} bytes: '{path}'"
  let maxName := if portable then 14 else 255
  for component in path.splitOn "/" do
    if strict && component.startsWith "-" then
      return some s!"leading '-' in a component of file name '{path}'"
    if component.utf8ByteSize > maxName then
      return some s!"limit {maxName} exceeded by length {component.utf8ByteSize} of file name component '{component}'"
    if portable then
      for c in component.toList do
        unless c.isAlphanum || c == '_' || c == '-' || c == '.' do
          return some s!"nonportable character '{c}' in file name '{path}'"
  return none

def runPathchk : Applet := fun prog args =>
  TextApplet.run "pathchk [-p] [-P] NAME..." (fun argv => do
    let opts ← TextApplet.parse argv ["-p", "-P", "--portability"] []
    if opts.operands.isEmpty then throw (IO.userError "missing operand")
    let portable := opts.has "-p" || opts.has "--portability"
    let strict := opts.has "-P" || opts.has "--portability"
    let mut status := exitOk
    for path in opts.operands do
      if let some problem := pathProblem path portable strict then
        reportError prog problem
        status := exitFail
    return status) prog args

/-- Multicall registration for `pathchk`. -/
abbrev PathchkApplet := AppletTag "pathchk" runPathchk

end Lutils
