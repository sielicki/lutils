-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Regex.Syntax

/- A byte-oriented Perl-style pattern subset. Alternation and repetition
compile to relative branches. The interpreter uses an explicit stack so
record length never determines the call-stack depth. -/
namespace Lutils.GrepPerl

open PosixRegex (captureLimit)

private abbrev ByteTest := UInt8 → Bool

private def fold (ignoreCase : Bool) (b : UInt8) : UInt8 :=
  if ignoreCase && 65 ≤ b && b ≤ 90 then b + 32 else b

private def digit (b : UInt8) : Bool := 48 ≤ b && b ≤ 57
private def word (b : UInt8) : Bool :=
  digit b || b == 95 || (97 ≤ fold true b && fold true b ≤ 122)

private def literal (ignoreCase : Bool) (c : Char) : ByteTest :=
  fun b => fold ignoreCase b == fold ignoreCase c.toNat.toUInt8

private def escapedTest (ignoreCase : Bool) (c : Char) : Except String ByteTest := do
  match c with
  | 'd' | 'D' => return fun b => digit b == (c == 'd')
  | 'w' | 'W' => return fun b => word b == (c == 'w')
  | 's' | 'S' => return fun b => (b == 32 || (9 ≤ b && b ≤ 13)) == (c == 's')
  | 'n' => return (· == 10)
  | 'r' => return (· == 13)
  | 't' => return (· == 9)
  | 'f' => return (· == 12)
  | _ =>
    if c.isAlphanum then throw s!"unsupported -P escape \\{c}"
    return literal ignoreCase c

private def parseClass (args : List Char) (ignoreCase : Bool) :
    Except String (ByteTest × List Char) := do
  let invert := args.head? == some '^'
  let mut rest := if invert then args.drop 1 else args
  let mut tests : List ByteTest := []
  while !rest.isEmpty do
    match rest with
    | ']' :: more =>
      if tests.isEmpty then throw "empty -P character class"
      let accepts : ByteTest := fun b => tests.any (fun test => test b) != invert
      return (accepts, more)
    | '[' :: ':' :: _ => throw "unsupported -P named character class"
    | '\\' :: c :: more =>
      tests := (← escapedTest ignoreCase c) :: tests
      rest := more
    | a :: '-' :: b :: more =>
      if b == ']' then
        tests := literal ignoreCase a :: tests
        rest := '-' :: b :: more
      else
        if b == '\\' || a > b then throw "invalid -P character range"
        let lo := a.toNat.toUInt8
        let hi := b.toNat.toUInt8
        let inside := fun x => decide (lo ≤ x ∧ x ≤ hi)
        tests := (fun x => inside x || (ignoreCase && (inside (fold true x) ||
          (97 ≤ x && x ≤ 122 && inside (x - 32))))) :: tests
        rest := more
    | c :: more =>
      tests := literal ignoreCase c :: tests
      rest := more
    | [] => break
  throw "unterminated -P character class"

private inductive Op where
  | byte (test : ByteTest)
  | run (test : ByteTest) (minimum : Nat)
  | beginLine | endLine
  | boundary (positive : Bool)
  | look (behind positive : Bool) (bytes : ByteArray)
  | capture (index : Nat) (opening : Bool)
  | reference (index : Nat)
  | choice (skip : Nat)
  | jump (skip : Nat)
  | again (back : Nat)
  deriving Inhabited

structure Program where
  private code : Array Op
  private groups : Nat
  private ignoreCase : Bool

private structure Fragment where
  code : Array Op := #[]
  nullable : Bool := true
  deriving Inhabited

private def maxPatternBytes : Nat := 4096
private def maxGroupDepth : Nat := 32

private def alternatives (branches : List Fragment) (last : Fragment) : Fragment :=
  branches.foldl (fun rhs lhs => {
    code := #[Op.choice (lhs.code.size + 1)] ++ lhs.code ++ #[Op.jump rhs.code.size] ++ rhs.code
    nullable := lhs.nullable || rhs.nullable
  }) last

private def quantify (piece : Fragment) (c : Char) : Except String Fragment := do
  if c == '?' then
    return { code := #[Op.choice piece.code.size] ++ piece.code }
  if piece.nullable then throw "unsupported repetition of an empty -P expression"
  if let [.byte test] := piece.code.toList then
    return { code := #[.run test (if c == '+' then 1 else 0)], nullable := c != '+' }
  let loop := piece.code.push (.again piece.code.size)
  if c == '+' then return { code := loop, nullable := false }
  return { code := #[Op.choice loop.size] ++ loop }

private def lookaround (args : List Char) : Except String (Op × List Char) := do
  let behind := args.head? == some '<'
  let sign :: rest := (if behind then args.drop 1 else args)
    | throw "invalid -P group"
  unless sign == '=' || sign == '!' do throw "unsupported -P group"
  let (body, tail) := rest.span (· != ')')
  if tail.isEmpty then throw "unclosed -P lookaround"
  if body.any (fun c => ".^$*+?{}[]\\(|".toList.contains c) then
    throw "only literal -P lookaround is supported"
  let bytes := ByteArray.mk (body.map (fun c => c.toNat.toUInt8)).toArray
  return (.look behind (sign == '=') bytes, tail.drop 1)

/-- Capture numbers follow opening parentheses. Only descent into a nested
group consumes a level of the depth budget. -/
private def group (args : List Char) (ignoreCase : Bool) (depth initial : Nat) :
    Except String (Fragment × List Char × Nat) := do
  let mut groups := initial
  let mut branches : List Fragment := []
  let mut current : Fragment := {}
  let mut rest := args
  while !rest.isEmpty do
    let c :: tail := rest | break
    rest := tail
    if c == ')' then
      if depth == 0 then throw "unexpected closing parenthesis in -P pattern"
      return (alternatives branches current, rest, groups)
    if c == '|' then
      branches := current :: branches
      current := {}
      continue
    let mut piece : Fragment := {}
    match c with
    | '(' =>
      if rest.head? == some '?' && rest[1]? != some ':' then
        let (op, more) ← lookaround (rest.drop 1)
        piece := { code := #[op] }
        rest := more
      else
        let capture := rest.head? != some '?'
        let index := groups
        if capture then groups := groups + 1 else rest := rest.drop 2
        let (body, more, total) ←
          if _allowed : depth < maxGroupDepth then group rest ignoreCase (depth + 1) groups
          else .error "excessive -P group nesting"
        if capture && index < captureLimit then
          piece := { body with code := #[Op.capture index true] ++ body.code ++ #[Op.capture index false] }
        else piece := body
        rest := more
        groups := total
    | '[' =>
      let (test, more) ← parseClass rest ignoreCase
      piece := { code := #[.byte test], nullable := false }
      rest := more
    | '\\' =>
      let esc :: more := rest | throw "incomplete -P escape"
      rest := more
      if esc.isDigit then
        let n := esc.toNat - '0'.toNat
        if n == 0 || n > groups || rest.head?.any Char.isDigit then
          throw "unsupported -P back-reference"
        piece := { code := #[.reference (n - 1)] }
      else if esc == 'b' || esc == 'B' then piece := { code := #[.boundary (esc == 'b')] }
      else if esc == 'A' then piece := { code := #[.beginLine] }
      else if esc == 'z' then piece := { code := #[.endLine] }
      else
        let test ← escapedTest ignoreCase esc
        piece := { code := #[.byte test], nullable := false }
    | '^' => piece := { code := #[.beginLine] }
    | '$' => piece := { code := #[.endLine] }
    | '.' => piece := { code := #[.byte (· != 10)], nullable := false }
    | '*' | '+' | '?' | '{' | '}' => throw "invalid or unsupported -P quantifier"
    | _ => piece := { code := #[.byte (literal ignoreCase c)], nullable := false }
    if let q :: more := rest then
      if q == '*' || q == '+' || q == '?' then
        piece ← quantify piece q
        rest := more
    current := { code := current.code ++ piece.code, nullable := current.nullable && piece.nullable }
  if depth != 0 then throw "missing closing parenthesis in -P pattern"
  return (alternatives branches current, [], groups)
termination_by maxGroupDepth - depth
decreasing_by omega

def compile (pattern : ByteArray) (ignoreCase : Bool) : Except String Program := do
  if pattern.size > maxPatternBytes then throw s!"-P pattern exceeds {maxPatternBytes} bytes"
  let chars := pattern.toList.map fun b => Char.ofNat b.toNat
  let (fragment, _, groups) ← group chars ignoreCase 0 0
  return ⟨fragment.code, min groups captureLimit, ignoreCase⟩

#guard
  let nested := fun n : Nat =>
    (String.ofList (List.replicate n '(' ++ ['x'] ++ List.replicate n ')')).toUTF8
  match compile (nested 32) false, compile (nested 33) false with
  | .ok program, .error msg => program.groups == 9 && msg == "excessive -P group nesting"
  | _, _ => false
#guard (compile (String.join (List.replicate 33 "(x)")).toUTF8 false).toOption.isSome
#guard match compile (ByteArray.mk (Array.replicate 4097 0)) false with
  | .error msg => msg == "-P pattern exceeds 4096 bytes"
  | .ok _ => false

private def matchesAt (bytes : ByteArray) (start count : Nat)
    (line : ByteArray) (pos : Nat) (ignoreCase : Bool) : Bool := Id.run do
  if pos + count > line.size then return false
  for i in [:count] do
    if fold ignoreCase bytes[start + i]! != fold ignoreCase line[pos + i]! then return false
  return true

/-- A greedy run of bytes uses a single checkpoint for its entire range. -/
private structure Checkpoint where
  pc : Nat
  pos : Nat
  minimum : Nat
  captures : Array (Nat × Nat)

private def wordBefore (bytes : ByteArray) (pos : Nat) : Bool :=
  pos > 0 && word bytes[pos - 1]!

private def wordAfter (bytes : ByteArray) (pos : Nat) : Bool :=
  pos < bytes.size && word bytes[pos]!

-- All candidate starts on a line share the step budget. Each candidate
-- gets a fresh backtracking stack, independently bounded in memory.
private def baseSteps : Nat := 1_000_000
private def stepsPerByte : Nat := 128
private def maxCheckpoints : Nat := 65_536

private def stepLimit (bytes : Nat) : Nat := baseSteps + bytes * stepsPerByte

@[inline] private def exhausted (limit steps checkpoints : Nat) : Bool :=
  steps > limit || checkpoints > maxCheckpoints

#guard !exhausted (stepLimit 1) 1000128 65536
#guard exhausted (stepLimit 1) 1000129 0 && exhausted (stepLimit 1) 0 65537

/-- Leftmost-first matching. Failed alternatives restore their captures.
Exhausting either limit is an error, never a silent mismatch. -/
def search (program : Program) (line : ByteArray) (offset : Nat)
    (nonempty wholeLine wholeWord : Bool) : Except String (Option (Nat × Nat)) := do
  if wholeLine && offset > 0 then return none
  let missing := line.size + 1
  let initial := Array.replicate program.groups (missing, missing)
  let mut steps := 0
  let limit := stepLimit line.size
  for start in [offset:line.size + 1] do
    if wholeLine && start > 0 then break
    if wholeWord && wordBefore line start then continue
    let mut checkpoints : Array Checkpoint := #[]
    let mut pc := 0
    let mut pos := start
    let mut captures := initial
    repeat
      if exhausted limit steps checkpoints.size then throw "-P match limit exceeded"
      steps := steps + 1
      let mut failed := false
      if let some op := program.code[pc]? then
        pc := pc + 1
        match op with
        | .byte test =>
          if pos < line.size && test line[pos]! then pos := pos + 1 else failed := true
        | .run test minimum =>
          let beginAt := pos
          while pos < line.size && test line[pos]! do pos := pos + 1
          steps := steps + (pos - beginAt)
          if pos < beginAt + minimum then failed := true
          else if pos > beginAt + minimum then
            checkpoints := checkpoints.push ⟨pc, pos - 1, beginAt + minimum, captures⟩
        | .beginLine => failed := pos != 0
        | .endLine => failed := pos != line.size
        | .boundary positive =>
          failed := (wordBefore line pos != wordAfter line pos) != positive
        | .look behind positive bytes =>
          let atPos := if behind then pos - bytes.size else pos
          steps := steps + bytes.size
          let ok := (!behind || pos >= bytes.size) &&
            matchesAt bytes 0 bytes.size line atPos program.ignoreCase
          failed := ok != positive
        | .capture index opening =>
          let pair := if opening then (pos, missing) else (captures[index]!.1, pos)
          captures := captures.set! index pair
        | .reference index =>
          let (a, b) := captures[index]!
          steps := steps + (b - a)
          if b == missing || !matchesAt line a (b - a) line pos program.ignoreCase then failed := true
          else pos := pos + (b - a)
        | .choice skip =>
          checkpoints := checkpoints.push ⟨pc + skip, pos, pos, captures⟩
        | .jump skip => pc := pc + skip
        | .again back =>
          checkpoints := checkpoints.push ⟨pc, pos, pos, captures⟩
          pc := pc - (back + 1)
      else
        if (!wholeLine || pos == line.size) && (!wholeWord || !wordAfter line pos) then
          -- With -o an empty match wins its ordered alternative, but
          -- prints nothing. Resume at the next byte rather than retrying
          -- later branches at this same position.
          if nonempty && pos == start then break
          return some (start, pos)
        failed := true
      if failed then
        let some choice := checkpoints.back? | break
        checkpoints := checkpoints.pop
        if choice.pos > choice.minimum then
          checkpoints := checkpoints.push { choice with pos := choice.pos - 1 }
        pc := choice.pc
        pos := choice.pos
        captures := choice.captures
  return none

end Lutils.GrepPerl
