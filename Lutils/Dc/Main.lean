-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.Calculator
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils
namespace Dc

inductive Binary where
  | add | sub | mul | div | mod | divMod | pow | swap

def Binary.parse : Char → Except String Binary
  | '+' => .ok .add
  | '-' => .ok .sub
  | '*' => .ok .mul
  | '/' => .ok .div
  | '%' => .ok .mod
  | '~' => .ok .divMod
  | '^' => .ok .pow
  | 'r' => .ok .swap
  | c => .error s!"unsupported operation '{c}'"

def Binary.eval (op : Binary) (a b : Int) (stack : List Int) : Except String (List Int) :=
  match op with
  | .add => .ok ((a + b) :: stack)
  | .sub => .ok ((a - b) :: stack)
  | .mul => .ok ((a * b) :: stack)
  | .div => if b = 0 then .error "division by zero" else .ok (a.tdiv b :: stack)
  | .mod => if b = 0 then .error "division by zero" else .ok (a.tmod b :: stack)
  | .divMod =>
    if b = 0 then .error "division by zero" else .ok (a.tmod b :: a.tdiv b :: stack)
  | .pow =>
    if Calculator.validExponent b then .ok ((a ^ b.toNat) :: stack)
    else .error "exponent out of range"
  | .swap => .ok (a :: b :: stack)

/-- Adding older entries preserves both errors and every entry below the result. -/
theorem Binary.eval_append (op : Binary) (a b : Int) (stack extra : List Int) :
    op.eval a b (stack ++ extra) = (· ++ extra) <$> op.eval a b stack := by
  cases op <;> simp only [Binary.eval] <;> (try split) <;> rfl

/-- The remainder sits above the quotient, including for negative operands. -/
theorem divMod_recombines (a b : Int) (stack : List Int) (hb : b ≠ 0) :
    ∃ r q, Binary.divMod.eval a b stack = .ok (r :: q :: stack) ∧ b * q + r = a :=
  ⟨a.tmod b, a.tdiv b, by simp [Binary.eval, hb], Int.mul_tdiv_add_tmod a b⟩

inductive Output where
  | lines (values : List Int)
  | raw (value : Int)
  deriving DecidableEq

inductive Step where
  | quit
  | done (stack : List Int)
  | emit (output : Output) (stack : List Int) (rest : List Char)
  deriving DecidableEq

/-- Pause at each print so later errors cannot suppress earlier output. -/
def advance (initial : List Int) (input : List Char) : Except String Step := do
  let mut stack := initial
  let mut rest := input
  -- Every iteration consumes at least one character.
  for _ in input do
    let c :: tail := rest | break
    rest := tail
    if isAsciiSpace c then continue
    if c == '#' then
      rest := tail.dropWhile (· != '\n')
      continue
    if c.isDigit || c == '_' then
      let (digits, more) := (if c == '_' then tail else c :: tail).span Char.isDigit
      let some n := (String.ofList digits).toNat? | throw "invalid number"
      stack := (if c == '_' then -Int.ofNat n else Int.ofNat n) :: stack
      rest := more
      continue
    match c with
    | 'q' => return .quit
    | 'c' => stack := []
    | 'f' => return .emit (.lines stack) stack tail
    | 'z' => stack := Int.ofNat stack.length :: stack
    | _ =>
      let b :: below := stack | throw "stack underflow"
      match c with
      | 'p' => return .emit (.lines [b]) stack tail
      | 'n' => return .emit (.raw b) below tail
      | 'd' => stack := b :: stack
      | 'R' => stack := below
      | _ =>
        let a :: older := below | throw "stack underflow"
        let op ← Binary.parse c
        stack ← op.eval a b older
  return .done stack

#guard advance [4] "zdR-".toList = .ok (.done [3])
#guard advance [] "_7 3 ~ f".toList = .ok (.emit (.lines [-1, -2]) [-1, -2] [])
#guard advance [4] "d+ # subtotal\n2^p+".toList = .ok (.emit (.lines [64]) [64] ['+'])
#guard advance [5, 6] "rnq".toList = .ok (.emit (.raw 6) [5] ['q'])
#guard advance [5] "q+".toList = .ok .quit
#guard advance [5] "?".toList = .error "stack underflow"
#guard advance [5, 6] "?".toList = .error "unsupported operation '?'"
#guard advance [] "1 0 /".toList = .error "division by zero"
#guard advance [] "4 _1 ^".toList = .error "exponent out of range"
#guard advance [] "1 100001 ^".toList = .error "exponent out of range"

end Dc

/-- None stops evaluation, including any remaining input files. -/
private def dcEval (initial : List Int) (script : String) : IO (Option (List Int)) := do
  let mut stack := initial
  let mut rest := script.toList
  repeat
    match ← IO.ofExcept (Dc.advance stack rest) with
    | .quit => return none
    | .done updated => return some updated
    | .emit output updated more =>
      match output with
      | .lines values => for n in values do IO.println n
      | .raw n => putStr (toString n)
      stack := updated
      rest := more

open scoped TextApplet in
def runDc : Applet := TextApplet.run "dc [-e SCRIPT] [-f FILE] [FILE]..." fun args => do
  let opts ← IO.ofExcept (cli% args ["-e" : required, "-f" : required])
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
