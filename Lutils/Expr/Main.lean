-- SPDX-License-Identifier: Apache-2.0
/- expr utility implementation. -/
import Lutils.Shared.TextApplet

namespace Lutils

private def exprValue (args : List String) : IO String := do
  match args with
  | [s] => return s
  | ["length", s] => return toString s.length
  | [a, op, b] =>
      let pair := a.toInt?.bind fun x => b.toInt?.map fun y => (x, y)
      let order := match pair with
        | some (x, y) => compare x y
        | none => compare a b
      match op with
      | "=" => return if order == .eq then "1" else "0"
      | "!=" => return if order != .eq then "1" else "0"
      | ">" => return if order == .gt then "1" else "0"
      | "<" => return if order == .lt then "1" else "0"
      | ">=" => return if order != .lt then "1" else "0"
      | "<=" => return if order != .gt then "1" else "0"
      | _ =>
          let some (x, y) := pair | throw (IO.userError "non-integer argument")
          if (op == "/" || op == "%") && y == 0 then
            throw (IO.userError "division by zero")
          match op with
          | "+" => return toString (x + y)
          | "-" => return toString (x - y)
          | "*" => return toString (x * y)
          | "/" => return toString (x.tdiv y)
          | "%" => return toString (x.tmod y)
          | _ => throw (IO.userError "syntax error")
  | _ => throw (IO.userError "syntax error")

def runExpr : Applet := TextApplet.run "expr EXPRESSION" fun args => do
  let value ← exprValue args
  putStr (value ++ "\n")
  return if value.isEmpty || value.toInt? == some 0 then exitFail else exitOk

/-- Standalone entry point for `expr`. -/
abbrev ExprApplet := AppletTag "expr" runExpr

end Lutils
