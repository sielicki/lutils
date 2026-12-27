-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

private abbrev BcVars := List (Char × Int)

private def bcVariable (c : Char) : Bool := 'a' ≤ c && c ≤ 'z'

private def bcPrecedence : Char → Nat
  | '+' | '-' => 1
  | '*' | '/' | '%' => 2
  | '^' => 3
  | _ => 0

private def bcCalculate (op : Char) (a b : Int) : IO Int := do
  if (op == '/' || op == '%') && b == 0 then throw (IO.userError "division by zero")
  match op with
  | '+' => return a + b
  | '-' => return a - b
  | '*' => return a * b
  | '/' => return a.tdiv b
  | '%' => return a.tmod b
  | '^' =>
    if b < 0 || b > 100000 || a.natAbs.log2 * b.toNat > 1000000 then
      throw (IO.userError "exponent out of range")
    return a ^ b.toNat
  | _ => throw (IO.userError "unsupported operation")

/-- Parse one expression and leave its closing parenthesis or weaker operator
for the caller. Only exponentiation binds at equal precedence on the right. -/
private partial def bcExpr (vars : BcVars) (input : List Char) (minimum depth : Nat) :
    IO (Int × List Char) := do
  if depth > 256 then throw (IO.userError "expression nested too deeply")
  let c :: tail := input.dropWhile isAsciiSpace | throw (IO.userError "expected an operand")
  let (first, rest) ← if c == '(' then do
      let (value, more) ← bcExpr vars tail 1 (depth + 1)
      let ')' :: after := more | throw (IO.userError "expected closing parenthesis")
      pure (value, after)
    else if c == '-' then do
      let (value, more) ← bcExpr vars tail 4 (depth + 1)
      pure (-value, more)
    else if bcVariable c then
      pure ((vars.lookup c).getD 0, tail)
    else do
      let (digits, more) := (c :: tail).span Char.isDigit
      let some n := (String.ofList digits).toNat? | throw (IO.userError "expected an integer")
      pure (Int.ofNat n, more)
  let mut left := first
  let mut remaining := rest.dropWhile isAsciiSpace
  repeat
    let op :: rhs := remaining | break
    let level := bcPrecedence op
    if level < minimum then break
    let (right, more) ← bcExpr vars rhs (if op == '^' then level else level + 1) (depth + 1)
    left ← bcCalculate op left right
    remaining := more
  return (left, remaining)

private def bcPrint (value : Int) (width : Nat) : IO Unit := do
  let mut digits := (toString value).toList
  while width > 0 do
    let rest := digits.drop width
    if rest.isEmpty then break
    IO.println (String.ofList (digits.take width) ++ "\\")
    digits := rest
  IO.println (String.ofList digits)
  (← IO.getStdout).flush

def runBc : Applet := TextApplet.run "bc [-q] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-q"] []
  let columns := ((← IO.getEnv "BC_LINE_LENGTH").bind String.toNat?).getD 70
  let width := if columns == 0 then 0 else if columns < 3 then 68 else columns - 2
  let mut vars : BcVars := []
  for file in opts.operands ++ ["-"] do
    let input ← if file == "-" then IO.getStdin
      else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .read
    repeat
      let line ← input.getLine
      if line.isEmpty then break
      for statement in ((line.splitOn "#").headD "").splitOn ";" do
        let text := statement.trimAscii.copy
        if text.isEmpty then continue
        if text == "quit" then return exitOk
        let (target, expr) ← match text.splitOn "=" with
          | [rhs] => pure ((none : Option Char), rhs)
          | [lhs, rhs] => do
            let [key] := lhs.trimAscii.copy.toList | throw (IO.userError "expected a variable")
            unless bcVariable key do throw (IO.userError "expected a variable")
            pure (some key, rhs)
          | _ => throw (IO.userError "unsupported assignment")
        if expr.contains "--" then throw (IO.userError "unsupported decrement")
        let (value, rest) ← bcExpr vars expr.toList 1 0
        unless rest.isEmpty do throw (IO.userError "unexpected token")
        match target with
        | some key => vars := (key, value) :: vars.filter (fun p => p.1 != key)
        | none => bcPrint value width
  return exitOk

abbrev BcApplet := AppletTag "bc" runBc

end Lutils
