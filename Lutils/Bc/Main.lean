-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils
namespace Bc

abbrev Vars := List (Char × Int)

private def isVariable (c : Char) : Bool := 'a' ≤ c && c ≤ 'z'

private def precedence : Char → Nat
  | '+' | '-' => 1
  | '*' | '/' | '%' => 2
  | '^' => 3
  | _ => 0

def calculate (op : Char) (a b : Int) : Except String Int :=
  match op with
  | '+' => .ok (a + b)
  | '-' => .ok (a - b)
  | '*' => .ok (a * b)
  | '/' => if b = 0 then .error "division by zero" else .ok (a.tdiv b)
  | '%' => if b = 0 then .error "division by zero" else .ok (a.tmod b)
  | '^' =>
    if b < 0 || b > 100000 || a.natAbs.log2 * b.toNat > 1000000 then
      .error "exponent out of range"
    else .ok (a ^ b.toNat)
  | _ => .error "unsupported operation"

/-- The two integer operators use the same rounding convention for any signs. -/
theorem division_recombines (a b : Int) (hb : b ≠ 0) :
    ∃ q r, calculate '/' a b = .ok q ∧ calculate '%' a b = .ok r ∧ b * q + r = a := by
  exact ⟨a.tdiv b, a.tmod b, by simp [calculate, hb], by simp [calculate, hb],
    Int.mul_tdiv_add_tmod a b⟩

/-- Return the value and any unconsumed suffix. Only a recursive descent
uses a nesting level, so a long sum does not exhaust the depth limit. -/
private def parseExpr (vars : Vars) (input : List Char) (minimum : Nat) :
    Nat → Except String (Int × List Char)
  | 0 => .error "expression nested too deeply"
  | budget + 1 => do
    let c :: tail := input.dropWhile isAsciiSpace | throw "expected an operand"
    let (first, rest) ← if c == '(' then do
        let (value, more) ← parseExpr vars tail 1 budget
        let ')' :: after := more | throw "expected closing parenthesis"
        pure (value, after)
      else if c == '-' then do
        let (value, more) ← parseExpr vars tail 4 budget
        pure (-value, more)
      else if isVariable c then
        pure ((vars.lookup c).getD 0, tail)
      else do
        let (digits, more) := (c :: tail).span Char.isDigit
        let some n := (String.ofList digits).toNat? | throw "expected an integer"
        pure (Int.ofNat n, more)
    let mut left := first
    let mut remaining := rest.dropWhile isAsciiSpace
    -- Every iteration consumes at least one operator from the suffix.
    for _ in rest do
      let op :: rhs := remaining | break
      let level := precedence op
      if level < minimum then break
      let next := if op == '^' then level else level + 1
      let (right, more) ← parseExpr vars rhs next budget
      left ← calculate op left right
      remaining := more
    return (left, remaining)

inductive Step where
  | quit
  | next (vars : Vars) (output : Option Int)
  deriving BEq

def statement (vars : Vars) (raw : String) : Except String Step := do
  let text := raw.trimAscii.copy
  if text.isEmpty then return .next vars none
  if text == "quit" then return .quit
  let (target, expr) ← match text.splitOn "=" with
    | [rhs] => pure ((none : Option Char), rhs)
    | [lhs, rhs] => do
      let [key] := lhs.trimAscii.copy.toList | throw "expected a variable"
      unless isVariable key do throw "expected a variable"
      pure (some key, rhs)
    | _ => throw "unsupported assignment"
  if expr.contains "--" then throw "unsupported decrement"
  let (value, rest) ← parseExpr vars expr.toList 1 257
  unless rest.isEmpty do throw "unexpected token"
  match target with
  | some key => return .next ((key, value) :: vars.filter (fun p => p.1 != key)) none
  | none => return .next vars (some value)

/-- Start every group with one character so progress is independent of the
width. The accumulator collects completed groups in reverse order. -/
def groups (extra : Nat) (acc : List (List Char)) : List Char → List (List Char)
  | [] => acc.reverse
  | c :: cs => groups extra ((c :: cs.take extra) :: acc) (cs.drop extra)
termination_by digits => digits.length
decreasing_by simp; omega

theorem groups_flatten (extra : Nat) (acc : List (List Char)) (digits : List Char) :
    (groups extra acc digits).flatten = acc.reverse.flatten ++ digits := by
  cases digits with
  | nil => simp [groups]
  | cons c cs =>
    rw [groups, groups_flatten extra _ (cs.drop extra)]
    simp
termination_by digits.length
decreasing_by simp; omega

def render (value : Int) (width : Nat) : String :=
  match width with
  | 0 => toString value
  | extra + 1 => "\\\n".intercalate ((groups extra [] (toString value).toList).map String.ofList)

def outputWidth (env : Option String) : Nat :=
  let columns := (env.bind String.toNat?).getD 70
  if columns == 0 then 0 else if columns < 3 then 68 else columns - 2

#guard (statement [] "2 + 3 * (5 - 1)").toOption == some (.next [] (some 14))
#guard (statement [] "2^3^2").toOption == some (.next [] (some 512))
#guard (statement [('x', 5)] "x = x * 2").toOption == some (.next [('x', 10)] none)
#guard (statement [] "-11 % 3").toOption == some (.next [] (some (-2)))
#guard (statement [] "2/0").toOption.isNone
#guard (statement [] "1 + (2 * 3").toOption.isNone
#guard (statement [] "2 3").toOption.isNone
#guard render (-12345) 3 == "-12\\\n345"
#guard render 12345 0 == "12345"

end Bc

def runBc : Applet := TextApplet.run "bc [-q] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-q"] []
  let width := Bc.outputWidth (← IO.getEnv "BC_LINE_LENGTH")
  let mut vars : Bc.Vars := []
  for file in opts.operands ++ ["-"] do
    let input ← if file == "-" then IO.getStdin
      else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .read
    repeat
      let line ← input.getLine
      if line.isEmpty then break
      for raw in ((line.splitOn "#").headD "").splitOn ";" do
        match ← IO.ofExcept (Bc.statement vars raw) with
        | .quit => return exitOk
        | .next updated output =>
          vars := updated
          if let some value := output then putStr (Bc.render value width ++ "\n")
  return exitOk

abbrev BcApplet := AppletTag "bc" runBc

end Lutils
