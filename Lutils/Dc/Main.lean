-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private def dcBinary (op : Char) (a b : Int) (stack : List Int) : IO (List Int) := do
  if b == 0 && ['/', '%', '~'].contains op then throw (IO.userError "division by zero")
  match op with
  | '+' => return (a + b) :: stack
  | '-' => return (a - b) :: stack
  | '*' => return (a * b) :: stack
  | '/' => return a.tdiv b :: stack
  | '%' => return a.tmod b :: stack
  | '~' => return a.tmod b :: a.tdiv b :: stack
  | '^' =>
    if b < 0 || b > 100000 then throw (IO.userError "exponent out of range")
    return (a ^ b.toNat) :: stack
  | 'r' => return a :: b :: stack
  | _ => throw (IO.userError s!"unsupported operation '{op}'")

/-- None stops evaluation, including any remaining input files. -/
private def dcEval (initial : List Int) (script : String) : IO (Option (List Int)) := do
  let mut stack := initial
  let mut rest := script.toList
  while !rest.isEmpty do
    let c :: tail := rest | break
    rest := tail
    if isAsciiSpace c then continue
    if c == '#' then
      rest := tail.dropWhile (· != '\n')
      continue
    if c.isDigit || c == '_' then
      let (digits, more) := (if c == '_' then tail else c :: tail).span Char.isDigit
      let some n := (String.ofList digits).toNat? | throw (IO.userError "invalid number")
      stack := (if c == '_' then -Int.ofNat n else Int.ofNat n) :: stack
      rest := more
      continue
    match c with
    | 'q' => return none
    | 'c' => stack := []
    | 'f' => for n in stack do IO.println n
    | 'z' => stack := Int.ofNat stack.length :: stack
    | _ =>
      let b :: below := stack | throw (IO.userError "stack underflow")
      match c with
      | 'p' => IO.println b
      | 'n' =>
        putStr (toString b)
        stack := below
      | 'd' => stack := b :: stack
      | 'R' => stack := below
      | _ =>
        let a :: older := below | throw (IO.userError "stack underflow")
        stack ← dcBinary c a b older
  return some stack

def runDc : Applet := TextApplet.run "dc [-e SCRIPT] [-f FILE] [FILE]..." fun args => do
  let opts ← TextApplet.parse args [] ["-e", "-f"]
  let mut stack : List Int := []
  for (flag, value) in opts.options.reverse do
    let script ← if flag == "-e" then pure value else readOperandText value
    let some updated ← dcEval stack script | return exitOk
    stack := updated
  let files := if opts.options.isEmpty then operandsOrStdin opts.operands else opts.operands
  for file in files do
    let input ← if file == "-" then IO.getStdin
      else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .read
    repeat
      let line ← input.getLine
      if line.isEmpty then break
      let some updated ← dcEval stack line | return exitOk
      stack := updated
      (← IO.getStdout).flush
  return exitOk

/-- Standalone entry point for `dc`. -/
abbrev DcApplet := AppletTag "dc" runDc

end Lutils
