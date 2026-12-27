-- SPDX-License-Identifier: Apache-2.0
/- Shell patterns over raw bytes, including slashes and leading dots. -/

namespace Lutils.Glob

private def between (lo hi b : UInt8) : Bool := lo ≤ b && b ≤ hi

private def alpha (b : UInt8) : Bool := between 65 90 b || between 97 122 b

private def alnum (b : UInt8) : Bool := alpha b || between 48 57 b

/-- POSIX bracket classes in the C locale. Bytes above ASCII belong to none of them. -/
def classTest? : String → Option (UInt8 → Bool)
  | "alnum" => some alnum
  | "alpha" => some alpha
  | "blank" => some (fun b => b == 9 || b == 32)
  | "cntrl" => some (fun b => b < 32 || b == 127)
  | "digit" => some (between 48 57)
  | "graph" => some (between 33 126)
  | "lower" => some (between 97 122)
  | "print" => some (between 32 126)
  | "punct" => some (fun b => between 33 126 b && !alnum b)
  | "space" => some (fun b => b == 32 || between 9 13 b)
  | "upper" => some (between 65 90)
  | "xdigit" => some (fun b => between 48 57 b || between 65 70 b || between 97 102 b)
  | _ => none

private def foldCase (insensitive : Bool) (b : UInt8) : UInt8 :=
  if insensitive && between 65 90 b then b + 32 else b

private def literal (insensitive : Bool) (b : UInt8) : UInt8 → Bool :=
  let target := foldCase insensitive b
  fun c => foldCase insensitive c == target

private inductive Member where
  | byte (b : UInt8)
  | named (test : UInt8 → Bool)
  | invalid

/-- Inside a bracket, escapes and single-byte collating elements can be range endpoints. -/
private def member (p : ByteArray) (i : Nat) : Option (Member × Nat) := do
  let b ← p[i]?
  if b == 92 then return (.byte (← p[i + 1]?), i + 2)
  if b == 91 then
    let marker := (p[i + 1]?).getD 0
    if marker == 58 || marker == 46 || marker == 61 then
      for h : j in [i + 2:p.size] do
        if p[j] == marker && p[j + 1]? == some 93 then
          if marker == 58 then
            let name := String.fromUTF8? (p.extract (i + 2) j)
            if let some test := name.bind classTest? then return (.named test, j + 2)
          else if j == i + 3 then
            return (.byte (← p[i + 2]?), j + 2)
          return (.invalid, j + 2)
        if p[j] == 93 && j != i + 2 then break
  return (.byte b, i + 1)

/-- An unclosed bracket falls back to a literal opening bracket. A leading closing
bracket is a member, as is a dash immediately before the closing bracket. -/
private def bracket? (p : ByteArray) (start : Nat) (insensitive : Bool) :
    Option ((UInt8 → Bool) × Nat) := do
  let negate := p[start]? == some 33 || p[start]? == some 94
  let body := if negate then start + 1 else start
  let mut next := body
  let mut tests : List (UInt8 → Bool) := []
  for h : i in [body:p.size] do
    if i < next then continue
    if i != body && p[i] == 93 then
      return ((fun b => tests.any (· b) != negate), i + 1)
    let (item, tail) ← member p i
    next := tail
    match item with
    | .invalid => return ((fun _ => false), p.size)
    | .named test => tests := test :: tests
    | .byte lo =>
      if p[tail]? == some 45 && p[tail + 1]? != some 93 then
        let (last, stop) ← member p (tail + 1)
        let .byte hi := last | return ((fun _ => false), p.size)
        let inRange := between (foldCase insensitive lo) (foldCase insensitive hi)
        tests := (fun b => inRange (foldCase insensitive b)) :: tests
        next := stop
      else
        tests := literal insensitive lo :: tests
  none

/-- A block consumes one byte per predicate. Only stars separate blocks. -/
abbrev Block := List (UInt8 → Bool)

inductive Pattern where
  | fixed (block : Block)
  | gaps (first : Block) (middle : List Block) (last : Block)
  | invalid

/-- Compile once per command-line pattern. Adjacent stars share a single gap. -/
def compile (raw : String) (insensitive : Bool := false) : Pattern := Id.run do
  let p := raw.toUTF8
  let mut next := 0
  let mut blocks : List Block := []
  let mut current : Block := []
  for h : i in [:p.size] do
    if i < next then continue
    match p[i] with
    | 42 =>
      if blocks.isEmpty || !current.isEmpty then
        blocks := current.reverse :: blocks
        current := []
    | 63 => current := (fun _ => true) :: current
    | 92 =>
      let some b := p[i + 1]? | return .invalid
      current := literal insensitive b :: current
      next := i + 2
    | 91 =>
      if let some (test, stop) := bracket? p (i + 1) insensitive then
        current := test :: current
        next := stop
      else current := literal insensitive 91 :: current
    | b => current := literal insensitive b :: current
  match blocks.reverse with
  | [] => return .fixed current.reverse
  | first :: middle => return .gaps first middle current.reverse

def matchesAt (name : ByteArray) (pos : Nat) : Block → Bool
  | [] => true
  | test :: rest =>
    if h : pos < name.size then test name[pos] && matchesAt name (pos + 1) rest else false

/-- The earliest occurrence of an interior block leaves every later block at least
as much room as any other choice. No star needs a stack of alternatives. -/
private def nextBlock? (name : ByteArray) (start stop : Nat) (block : Block) : Option Nat := Id.run do
  let len := block.length
  if start + len > stop then return none
  for i in [start:stop - len + 1] do
    if matchesAt name i block then return some (i + len)
  return none

private def matchesMiddle (name : ByteArray) (start stop : Nat) : List Block → Bool
  | [] => true
  | block :: rest =>
    match nextBlock? name start stop block with
    | none => false
    | some pos => matchesMiddle name pos stop rest

def Pattern.matches (pattern : Pattern) (name : ByteArray) : Bool :=
  match pattern with
  | .invalid => false
  | .fixed block => block.length == name.size && matchesAt name 0 block
  | .gaps first middle last =>
    let stop := name.size - last.length
    decide (first.length + last.length ≤ name.size) &&
      (matchesAt name 0 first && (matchesAt name stop last &&
        matchesMiddle name first.length stop middle))

/-- With one star, success is equivalent to a gap of some nonnegative length
between the two anchored blocks. In particular the blocks cannot overlap. -/
theorem oneStar_iff (name : ByteArray) (first last : Block) :
    (Pattern.gaps first [] last).matches name = true ↔
      ∃ gap, first.length + gap + last.length = name.size ∧
        matchesAt name 0 first = true ∧ matchesAt name (first.length + gap) last = true := by
  simp only [Pattern.matches, matchesMiddle, Bool.and_true, Bool.and_eq_true, decide_eq_true_eq]
  constructor
  · rintro ⟨fits, left, right⟩
    refine ⟨name.size - last.length - first.length, by omega, left, ?_⟩
    rw [show first.length + (name.size - last.length - first.length) = name.size - last.length by omega]
    exact right
  · rintro ⟨gap, size, left, right⟩
    refine ⟨by omega, left, ?_⟩
    rw [show name.size - last.length = first.length + gap by omega]
    exact right

#guard (compile "*.so*").matches "lib/.hidden/libx.so.1".toUTF8
#guard (compile "a**b*c*cd").matches "abcccd".toUTF8
#guard !(compile "ab*bc").matches "abc".toUTF8
#guard (compile "ab*bc").matches "abbc".toUTF8
#guard !(compile "*.[a-z][Tt]X?").matches "dir/.AtXt".toUTF8
#guard (compile "*/[A-Z][!0-9].txt" true).matches "dir/ab.TXT".toUTF8
#guard (compile "[[:digit:]][[:xdigit:]][[:blank:]]").matches "7f\t".toUTF8
#guard (compile "[[.A.]-[.Z.]][[=a=]]").matches "Ka".toUTF8
#guard (compile "[]-][^x]\\?\\*").matches "]y?*".toUTF8
#guard (compile "[abc").matches "[abc".toUTF8
#guard !(compile "x\\").matches "x".toUTF8
#guard (compile "raw-?").matches (ByteArray.mk #[114, 97, 119, 45, 255])
#guard !(compile "raw-[?]").matches (ByteArray.mk #[114, 97, 119, 45, 255])

end Lutils.Glob
