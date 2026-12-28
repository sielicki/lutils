-- SPDX-License-Identifier: Apache-2.0
/- Byte-preserving records and pure evaluation of scalar awk actions. -/
import Lutils.Shared.Ascii
import Lutils.Shared.Decimal
import Lutils.Shared.Substitution

namespace Lutils.Awk

/-- Addition uses the finer input scale, even when the accumulator was an integer. -/
def add (a b : Decimal) : Decimal :=
  let scale := max a.scale b.scale
  { value := a.atScale scale + b.atScale scale, scale }

/-- Repeated additions retain the same value at any common precision. -/
theorem add_atScale (a b : Decimal) (scale : Nat) (fits : max a.scale b.scale ≤ scale) :
    (add a b).atScale scale = a.atScale scale + b.atScale scale := by
  have left : max a.scale b.scale - a.scale + (scale - max a.scale b.scale) =
      scale - a.scale := by omega
  have right : max a.scale b.scale - b.scale + (scale - max a.scale b.scale) =
      scale - b.scale := by omega
  simp only [add, Decimal.atScale, Int.add_mul, Int.mul_assoc, ← Int.pow_add, left, right]

private def numericText (d : Decimal) : String :=
  if d.scale == 0 then toString d.value
  else
    -- Reserve at least one digit before the decimal point.
    let digits := padLeft (d.scale + 1) '0' (toString d.value.natAbs)
    let sign := if d.value < 0 then "-" else ""
    let whole := (digits.dropEnd d.scale).copy
    let fraction := ((digits.takeEnd d.scale).dropEndWhile '0').copy
    if fraction.isEmpty then sign ++ whole else sign ++ whole ++ "." ++ fraction

/-- Input fields retain their original bytes, including leading zeroes, until
an arithmetic operation needs their numeric value. Quoted literals are strings. -/
inductive Value where
  | input (bytes : ByteArray)
  | text (bytes : ByteArray)
  | number (n : Decimal)
  | unset

private def zero : Decimal := { value := 0, scale := 0 }

private def Value.bytes : Value → ByteArray
  | .input b | .text b => b
  | .number n => (numericText n).toUTF8
  | .unset => ByteArray.empty

private def inputNumber (b : ByteArray) : Option Decimal :=
  (String.fromUTF8? b).bind fun s => parseDecimal s.trimAscii.copy

private def Value.numeric? : Value → Option Decimal
  | .number n => some n
  | .unset => some zero
  | .input b => inputNumber b
  | .text _ => none

private def Value.arithmetic (v : Value) : Decimal :=
  match v with
  | .text b => (inputNumber b).getD zero
  | _ => v.numeric?.getD zero

private def Value.truth (v : Value) : Bool :=
  match v.numeric? with
  | some n => n.value != 0
  | none => !v.bytes.isEmpty

private def order (a b : Value) : Ordering :=
  match a.numeric?, b.numeric? with
  | some x, some y =>
    let scale := max x.scale y.scale
    compare (x.atScale scale) (y.atScale scale)
  | _, _ => compare a.bytes.toList b.bytes.toList

abbrev Vars := List (String × Value)

inductive Item where
  | column (index : Nat)
  | finalColumn | nf | nr | fnr | filename
  | lookup (name : String)
  | literal (value : Value)
  | length (arg : Item)
  | upper (arg : Item)
  | plus (left right : Item)
  | minus (left right : Item)

inductive Condition where
  | always
  | truthy (item : Item)
  | regex (item : Item) (pattern : PosixRegex.Program) (negate : Bool)
  | relation (lhs rhs : Item) (accept : Ordering → Bool)

inductive FormatPart where
  | literal (bytes : ByteArray)
  | decimal (arg : Item) (width : Nat) (zeroPad : Bool)
  | string (arg : Item) (width : Nat)

inductive Statement where
  | assign (name : String) (value : Item)
  | print (items : List Item)
  | printf (parts : Array FormatPart)
  | substitute (rewrite : ByteArray → ByteArray)

structure Program where
  initial : List Statement := []
  rule : Option (Condition × List Statement) := none
  ending : Option (List Statement) := none

private def space : UInt8 := ' '.toNat.toUInt8

structure State where
  vars : Vars := []
  separator : UInt8 := space
  file : String := ""
  nr : Nat := 0
  fnr : Nat := 0
  line : ByteArray := ByteArray.empty
  cols : Array ByteArray := #[]

/-- The default separator folds runs of spaces and tabs. An explicit
non-space separator preserves leading, interior and trailing empty fields. -/
def fields (line : ByteArray) (separator : UInt8) : Array ByteArray := Id.run do
  let foldBlanks := separator == space
  let isBoundary := fun (c : UInt8) => c == separator || (foldBlanks && c == Ascii.Control.ht.byte)
  let mut start := 0
  let mut columns := #[]
  if line.isEmpty then return columns
  for h : i in [:line.size] do
    if isBoundary line[i] then
      if start < i || !foldBlanks then columns := columns.push (line.extract start i)
      start := i + 1
  if start < line.size || !foldBlanks then columns := columns.push (line.extract start line.size)
  return columns

def State.withLine (s : State) (line : ByteArray) : State :=
  { s with line, cols := fields line s.separator }

def State.next (s : State) (line : ByteArray) : State :=
  { (s.withLine line) with nr := s.nr + 1, fnr := s.fnr + 1 }

private def column (line : ByteArray) (cols : Array ByteArray) : Nat → ByteArray
  | 0 => line
  | n + 1 => cols[n]?.getD ByteArray.empty

/-- Render a print list directly as bytes. A bare print selects the whole record. -/
def render (value : Item → ByteArray) : List Item → ByteArray
  | [] => (value (.column 0)).push Ascii.Control.lf.byte
  | first :: rest =>
    (rest.foldl (fun out item => out.push space ++ value item) (value first)).push Ascii.Control.lf.byte

/-- Even an empty field retains its separator. No input byte is decoded or dropped. -/
theorem render_spec (value : Item → ByteArray) (first : Item) (rest : List Item) :
    (render value (first :: rest)).data.toList =
      (value first).data.toList ++
        rest.flatMap (fun i => ' '.toNat.toUInt8 :: (value i).data.toList) ++ [Ascii.Control.lf.byte] := by
  have aux (items : List Item) (acc : ByteArray) :
      (items.foldl (fun out item => out.push space ++ value item) acc).data.toList =
        acc.data.toList ++ items.flatMap (fun i => space :: (value i).data.toList) := by
    induction items generalizing acc with
    | nil => simp
    | cons item items ih =>
      rw [List.foldl_cons, ih]
      simp [List.append_assoc]
  rw [render, ByteArray.data_push, Array.toList_push, aux, space]

private def count (n : Nat) : Value := .number { value := n, scale := 0 }

def upper (bytes : ByteArray) : ByteArray := ⟨bytes.data.map Ascii.toUpper⟩

/-- Reapplying ASCII case conversion cannot change a converted record. -/
theorem upper_idempotent (bytes : ByteArray) : upper (upper bytes) = upper bytes := by
  have twice : Ascii.toUpper ∘ Ascii.toUpper = Ascii.toUpper := funext Ascii.toUpper_idempotent
  apply ByteArray.ext
  simp only [upper, Array.map_map, twice]

private def eval (r : State) : Item → Value
  | .column n => .input (column r.line r.cols n)
  | .finalColumn => .input (column r.line r.cols r.cols.size)
  | .nf => count r.cols.size
  | .nr => count r.nr
  | .fnr => count r.fnr
  | .filename => .text r.file.toUTF8
  | .lookup name => (r.vars.lookup name).getD .unset
  | .literal v => v
  | .length arg => count (eval r arg).bytes.size
  | .upper arg => .text (upper (eval r arg).bytes)
  | .plus a b => .number (add (eval r a).arithmetic (eval r b).arithmetic)
  | .minus a b =>
    let rhs := (eval r b).arithmetic
    .number (add (eval r a).arithmetic { rhs with value := -rhs.value })

private def matchesRecord (r : State) : Condition → Bool
  | .always => true
  | .truthy arg => (eval r arg).truth
  | .regex arg re negate => (!(re.find (eval r arg).bytes 0).isEmpty) != negate
  | .relation lhs rhs accept => accept (order (eval r lhs) (eval r rhs))

/-- Restart at the end of the match, advancing one byte for an empty match. -/
private def nextSearchOffset (first stop : Nat) : Nat := max (first + 1) stop

-- Search the original record. An empty match immediately after a
-- replacement does not insert another copy.
private def replaceAll (re : PosixRegex.Program) (parts : Array SedPart) (input : ByteArray) :
    ByteArray :=
  go 0 none ByteArray.empty
where
  go (cursor : Nat) (copied : Option Nat) (out : ByteArray) : ByteArray :=
    let bounds := re.find input cursor
    match bounds[0]?, bounds[1]? with
    | some first, some stop =>
      if _valid : cursor ≤ first ∧ first ≤ stop ∧ stop ≤ input.size then
        let out := if copied == some stop then out else
          let start := copied.getD 0
          sedExpand input bounds parts (input.copySlice start out out.size (first - start) false)
        go (nextSearchOffset first stop) (some stop) out
      else input
    | _, _ =>
      match copied with
      | none => input
      | some start => out ++ input.extract start input.size
  termination_by input.size + 1 - cursor
  decreasing_by
    unfold nextSearchOffset
    omega

/-- Reuse whole-match expansion for `&`. AWK replacements have no numbered captures. -/
def substitution (re : PosixRegex.Program) (replacement : String) :
    Except String (ByteArray → ByteArray) := do
  let (parts, last) ← sedParts replacement
  unless last == 0 do throw "unsupported replacement back-reference"
  return replaceAll re parts

/-- Integer conversions truncate toward zero. Zero padding follows the
minus sign, which consumes one position in the requested field width. -/
private def formatInteger (d : Decimal) (width : Nat) (zeroPad : Bool) : String :=
  let n := d.value.tdiv (10 ^ d.scale)
  if zeroPad && n < 0 then "-" ++ padLeft (width - 1) '0' (toString n.natAbs)
  else padLeft width (if zeroPad then '0' else ' ') (toString n)

private def formatted (r : State) : FormatPart → ByteArray
  | .literal bytes => bytes
  | .string arg width =>
    let bytes := (eval r arg).bytes
    ByteArray.mk (Array.replicate (width - bytes.size) space) ++ bytes
  | .decimal arg width zeroPad =>
    (formatInteger (eval r arg).arithmetic width zeroPad).toUTF8

/-- Assignments and substitutions are visible to all later actions, including END. -/
def execute (initial : State) (actions : List Statement) : State × ByteArray := Id.run do
  let mut r := initial
  let mut out := ByteArray.empty
  for action in actions do
    match action with
    | .assign name item =>
      let value := eval r item
      r := { r with vars := (name, value) :: r.vars.filter (fun entry => entry.1 != name) }
    | .print items => out := out ++ render (fun item => (eval r item).bytes) items
    | .printf parts => for part in parts do out := out ++ formatted r part
    | .substitute rewrite => r := r.withLine (rewrite r.line)
  return (r, out)

def Program.step (p : Program) (r : State) : State × ByteArray :=
  match p.rule with
  | some (cond, actions) =>
    if matchesRecord r cond then execute r actions else (r, ByteArray.empty)
  | none => (r, ByteArray.empty)

#guard upper (ByteArray.mk #[97, 90, 255, 122]) == ByteArray.mk #[65, 90, 255, 90]
#guard upper (ByteArray.mk #[96, 123, 0, 128]) == ByteArray.mk #[96, 123, 0, 128]
#guard fields "\ta\t\tb \t".toUTF8 32 == #["a".toUTF8, "b".toUTF8]
#guard fields "\ta\t\tb \t".toUTF8 9 ==
  #[ByteArray.empty, "a".toUTF8, ByteArray.empty, "b ".toUTF8, ByteArray.empty]
#guard numericText { value := 30, scale := 4 } == "0.003"
#guard formatInteger { value := -39, scale := 1 } 4 true == "-003"
#guard formatInteger { value := -39, scale := 1 } 4 false == "  -3"

end Lutils.Awk
