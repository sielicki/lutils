-- SPDX-License-Identifier: Apache-2.0
/- test utility implementation. -/
import Lutils.Shared.Common

namespace Lutils

private def isNewerFile (a b : System.FilePath) : IO Bool := do
  let .ok lhs ← a.metadata.toBaseIO | return false
  let .ok rhs ← b.metadata.toBaseIO | return true
  return compare lhs.modified rhs.modified == .gt

private def testBinary (a op b : String) : IO Bool := do
  if op == "=" || op == "==" then return a == b
  if op == "!=" then return a != b
  if op == "-nt" then return ← isNewerFile a b
  if op == "-ot" then return ← isNewerFile b a
  let some x := a.toInt? | throw (IO.userError s!"integer expected: '{a}'")
  let some y := b.toInt? | throw (IO.userError s!"integer expected: '{b}'")
  match op with
  | "-eq" => return x == y
  | "-ne" => return x != y
  | "-lt" => return x < y
  | "-le" => return x ≤ y
  | "-gt" => return x > y
  | "-ge" => return x ≥ y
  | _ => throw (IO.userError s!"unknown operator: '{op}'")

private def testPredicate : List String → IO Bool
  | [] => pure false
  | [s] => pure (!s.isEmpty)
  | [a, op, b] => do
      if a == "!" && op.startsWith "-" &&
          !["-eq", "-ne", "-lt", "-gt", "-le", "-ge", "-nt", "-ot"].contains op then
        return !(← testPredicate [op, b])
      testBinary a op b
  | "!" :: rest => do return !(← testPredicate rest)
  | ["-z", s] => pure s.isEmpty
  | ["-n", s] => pure (!s.isEmpty)
  | [op, s] => do
      unless ["-d", "-e", "-f", "-h", "-L", "-s"].contains op do
        throw (IO.userError s!"unknown predicate: '{op}'")
      let path : System.FilePath := s
      let link := op == "-h" || op == "-L"
      let .ok md ← (if link then path.symlinkMetadata else path.metadata).toBaseIO
        | return false
      match op with
      | "-d" => return md.type == .dir
      | "-f" => return md.type == .file
      | "-s" => return md.byteSize > 0
      | "-e" => return true
      | _ => return md.type == .symlink
  | _ => throw (IO.userError "invalid expression")

/-- `test [EXPRESSION]` supports strings, integers, and file predicates including
`test FILE1 -nt FILE2` and `test FILE1 -ot FILE2` for modification times. -/
def runTest : Applet := fun prog args => do
  try
    return if ← testPredicate args then exitOk else exitFail
  catch e =>
    reportError prog (describeError e)
    return exitUsage

/-- Standalone entry point for `test`. -/
abbrev TestApplet := AppletTag "test" runTest

end Lutils
