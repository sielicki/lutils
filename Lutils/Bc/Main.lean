-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Calculator
import Lutils.Shared.Cli
import Lutils.Shared.Decimal
import Lutils.Shared.TextApplet

namespace Lutils
namespace Bc

structure State where
  vars : List (Char × Decimal) := []
  scale : Nat := 0

private def integer (n : Int) : Decimal := { value := n, scale := 0 }

private def asInteger (d : Decimal) : Except String Int :=
  let unit := (10 : Int) ^ d.scale
  if d.value.tmod unit = 0 then .ok (d.value.tdiv unit) else .error "expected an integer"

private def isVariable (c : Char) : Bool := 'a' ≤ c && c ≤ 'z'

private def precedence : Char → Nat
  | '+' | '-' => 1
  | '*' | '/' | '%' => 2
  | '^' => 3
  | _ => 0

private def lowestPrecedence := precedence '+'
private def unaryPrecedence := precedence '^' + 1
private def maxNesting := 256

-- Estimate growth before raising the unscaled coefficient to a power.
-- The estimate uses floor(log₂ |base|), so it is not an exact bit count.
private def maxEstimatedPowerBits := 1_000_000

private def powerFits (base : Int) (n : Nat) : Bool :=
  base.natAbs.log2 * n ≤ maxEstimatedPowerBits

#guard powerFits 1024 100000 && !powerFits 2048 100000

/-- Truncate once after multiplying or taking a power. Avoid constructing
a huge divisor if all significant digits will be discarded. -/
private def truncateTo (value : Int) (places limit : Nat) : Decimal :=
  let drop := places - limit
  let result := if drop = 0 then value else if drop > value.natAbs.log2 then 0
    else value.tdiv (10 ^ drop)
  { value := result, scale := min places limit }

def calculate (scale : Nat) (op : Char) (a b : Decimal) : Except String Decimal :=
  let common := max a.scale b.scale
  match op with
  | '+' => .ok { value := a.atScale common + b.atScale common, scale := common }
  | '-' => .ok { value := a.atScale common - b.atScale common, scale := common }
  | '*' => .ok (truncateTo (a.value * b.value) (a.scale + b.scale) (max scale common))
  | '/' | '%' =>
    if b.value = 0 then .error "division by zero"
    else
      -- Align the dividend with the exact product of divisor and quotient.
      let places := max a.scale (scale + b.scale)
      let x := a.atScale places
      let y := b.atScale (places - scale)
      if op == '/' then .ok { value := x.tdiv y, scale }
      else .ok { value := x.tmod y, scale := places }
  | '^' => do
    let n ← asInteger b
    unless Calculator.validExponent n && powerFits a.value n.toNat do
      throw "exponent out of range"
    return truncateTo (a.value ^ n.toNat) (a.scale * n.toNat) (max scale a.scale)
  | _ => .error "unsupported operation"

/-- For any signs and scales the remainder recovers all the digits lost
by the truncated quotient, measured in units of the remainder's scale. -/
theorem division_recombines (scale : Nat) (a b : Decimal) (hb : b.value ≠ 0) :
    let places := max a.scale (scale + b.scale)
    ∃ q r, calculate scale '/' a b = .ok { value := q, scale } ∧
      calculate scale '%' a b = .ok { value := r, scale := places } ∧
      b.atScale (places - scale) * q + r = a.atScale places := by
  let places := max a.scale (scale + b.scale)
  let x := a.atScale places
  let y := b.atScale (places - scale)
  exact ⟨x.tdiv y, x.tmod y, by simp [calculate, hb, x, y, places],
    by simp [calculate, hb, x, y, places], Int.mul_tdiv_add_tmod x y⟩

/-- Return the value and any unconsumed suffix. Only a recursive descent
uses a nesting level, so a long sum does not exhaust the depth limit. -/
private def parseExpr (state : State) (input : List Char) (minimum : Nat) :
    Nat → Except String (Decimal × List Char)
  | 0 => .error "expression nested too deeply"
  | budget + 1 => do
    let c :: tail := input.dropWhile isAsciiSpace | throw "expected an operand"
    let (first, rest) ← if c == '(' then do
        let (value, more) ← parseExpr state tail lowestPrecedence budget
        let ')' :: after := more | throw "expected closing parenthesis"
        pure (value, after)
      else if c == '-' then do
        let (value, more) ← parseExpr state tail unaryPrecedence budget
        pure ({ value with value := -value.value }, more)
      else if let 's' :: 'c' :: 'a' :: 'l' :: 'e' :: more := c :: tail then
        pure (integer state.scale, more)
      else if isVariable c then
        pure ((state.vars.lookup c).getD (integer 0), tail)
      else do
        let (digits, more) := (c :: tail).span Char.isDigit
        let some n := (String.ofList digits).toNat? | throw "expected an integer"
        pure (integer n, more)
    let mut left := first
    let mut remaining := rest.dropWhile isAsciiSpace
    -- Every iteration consumes at least one operator from the suffix.
    for _ in rest do
      let op :: rhs := remaining | break
      let level := precedence op
      if level < minimum then break
      let next := if op == '^' then level else level + 1
      let (right, more) ← parseExpr state rhs next budget
      left ← calculate state.scale op left right
      remaining := more
    return (left, remaining)

inductive Step where
  | quit
  | next (state : State) (output : Option Decimal)

private inductive Target where
  | display
  | scale
  | assign (key : Char)

def statement (state : State) (raw : String) : Except String Step := do
  let text := raw.trimAscii.copy
  if text.isEmpty then return .next state none
  if text == "quit" then return .quit
  let (target, expr) ← match text.splitOn "=" with
    | [rhs] => pure (Target.display, rhs)
    | [lhs, rhs] => do
      let name := lhs.trimAscii.copy
      if name == "scale" then pure (Target.scale, rhs)
      else
        let [key] := name.toList | throw "expected a variable"
        unless isVariable key do throw "expected a variable"
        pure (Target.assign key, rhs)
    | _ => throw "unsupported assignment"
  if expr.contains "--" then throw "unsupported decrement"
  -- The root consumes one level before the first nested expression.
  let (value, rest) ← parseExpr state expr.toList lowestPrecedence (maxNesting + 1)
  unless rest.isEmpty do throw "unexpected token"
  match target with
  | .display => return .next state (some value)
  | .assign key =>
    let vars := (key, value) :: state.vars.filter (fun p => p.1 != key)
    return .next { state with vars } none
  | .scale =>
    let scale ← asInteger value
    if scale < 0 || scale > maxDecimalScale then throw "scale out of range"
    return .next { state with scale := scale.toNat } none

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

/-- Keep trailing fractional zeros, omit a zero integer part and print zero as "0". -/
private def display (d : Decimal) : String :=
  if d.value == 0 || d.scale == 0 then toString d.value
  else
    let sign := if d.value < 0 then "-" else ""
    let digits := padLeft d.scale '0' (toString d.value.natAbs)
    let point := digits.length - d.scale
    sign ++ (digits.take point).copy ++ "." ++ (digits.drop point).copy

def render (value : Decimal) (width : Nat) : String :=
  let text := display value
  match width with
  | 0 => text
  | extra + 1 => "\\\n".intercalate ((groups extra [] text.toList).map String.ofList)

private def defaultColumns := 70
private def continuationColumns := 2  -- backslash and newline

def outputWidth (env : Option String) : Nat :=
  let columns := (env.bind String.toNat?).getD defaultColumns
  if columns == 0 then 0
  else (if columns ≤ continuationColumns then defaultColumns else columns) - continuationColumns

#guard outputWidth none == 68 && outputWidth (some "0") == 0
#guard outputWidth (some "2") == 68 && outputWidth (some "3") == 1

private def mathScale := 20

open scoped TextApplet in
def parse (args : List String) : Except String (State × List String) := do
  let opts ← cli% args ["-q", "-l", "-ql", "-lq"]
  let scale := if opts.flags.any (·.contains 'l') then mathScale else 0
  return ({ scale }, opts.operands)

private def result (state : State) (text : String) : Option String := do
  let .next _ (some d) ← (statement state text).toOption | none
  return display d

#guard result {} "2 + 3 * (5 - 1)" == some "14"
#guard result {} "2^3^2" == some "512"
#guard result {} "-2^2" == some "4"
#guard (statement {} "1^100001").toOption.isNone
#guard result {} "-11 % 3" == some "-2"
#guard (statement { vars := [('x', integer 5)] } "x = x * 2").toOption.any fun
  | .next state none => result state "x" == some "10"
  | _ => false
#guard (statement {} "2/0").toOption.isNone
#guard (statement {} "1 + (2 * 3").toOption.isNone
#guard (statement {} "2 3").toOption.isNone
#guard render (integer (-12345)) 3 == "-12\\\n345"
#guard render (integer 12345) 0 == "12345"
#guard (parse ["-l"]).toOption.any fun (state, _) =>
  result state "3/2" == some "1.50000000000000000000"
#guard result { scale := 3 } "-1/6" == some "-.166"
#guard result { scale := 3 } "(1/3)*3" == some ".999"
#guard result { scale := 3 } "(1/2)^2" == some ".250"
#guard result { scale := 3 } "1/(2/3)" == some "1.501"
#guard result { scale := 3 } "1%(2/3)" == some ".000334"
#guard result { scale := 3 } "1/10000" == some "0"
#guard (statement {} "scale=10001").toOption.isNone

end Bc

private def bcUsage := s!"bc [-ql] [FILE]...\n  -l  Set the initial scale to {Bc.mathScale}. " ++
  "Math library functions are unavailable.\n" ++
  s!"Accepts integer literals, nonnegative integer powers and scale values from 0 to {maxDecimalScale}."

def runBc : Applet := TextApplet.run bcUsage fun args => do
  let (initial, files) ← IO.ofExcept (Bc.parse args)
  let width := Bc.outputWidth (← IO.getEnv "BC_LINE_LENGTH")
  let mut state := initial
  for file in files ++ ["-"] do
    let input ← if file == "-" then IO.getStdin
      else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .read
    repeat
      let line ← input.getLine
      if line.isEmpty then break
      for raw in ((line.splitOn "#").headD "").splitOn ";" do
        match ← IO.ofExcept (Bc.statement state raw) with
        | .quit => return exitOk
        | .next updated output =>
          state := updated
          if let some value := output then putStr (Bc.render value width ++ "\n")
  return exitOk

abbrev BcApplet := AppletTag "bc" runBc

end Lutils
