-- SPDX-License-Identifier: Apache-2.0
/- Byte-oriented regular expression search. -/
import Lutils.Shared.Regex.Parser
import Std.Data.HashSet

namespace Lutils.PosixRegex

private inductive Op where
  | accept
  | byte (test : UInt8 → Bool) (next : Nat)
  | anchor (kind : Anchor) (next : Nat)
  | save (slot next : Nat)
  | reference (slot next : Nat)
  | split (first second : Nat)
  | counted (lower : Nat) (upper : Option Nat) (body next : Nat)
  deriving Inhabited

structure Program where
  private code : Array Op
  private entry : Nat
  private insensitive : Bool
  private multiline : Bool
  private references : List Nat
  captures : Nat
  deriving Inhabited

/-- Emit each node with its continuation already known. A loop reserves its
branch before emitting the body so the back edge has a stable destination.
Intervals use counters instead of expanding copies of their subexpressions. -/
private def emit (expr : Expr) (next : Nat) (code : Array Op) : Nat × Array Op :=
  match expr with
  | .empty => (next, code)
  | .byte test => (code.size, code.push (.byte test next))
  | .anchor kind => (code.size, code.push (.anchor kind next))
  | .reference i => (code.size, code.push (.reference (2 * (i - 1)) next))
  | .capture i body =>
    if i > captureLimit then emit body next code else
    let slot := 2 * (i - 1)
    let (entry, code) := emit body code.size (code.push (.save (slot + 1) next))
    (code.size, code.push (.save slot entry))
  | .concat left right =>
    let (entry, code) := emit right next code
    emit left entry code
  | .choice left right =>
    let (a, code) := emit left next code
    let (b, code) := emit right next code
    (code.size, code.push (.split a b))
  | .times body lower upper =>
    if upper == some 0 then (next, code)
    else if upper == some 1 then
      let (entry, code) := emit body next code
      if lower == 0 then (code.size, code.push (.split entry next)) else (entry, code)
    else
      let gate := code.size
      let (entry, code) := emit body gate (code.push .accept)
      if upper.isNone && lower ≤ 1 then
        (if lower == 0 then gate else entry, code.modify gate fun _ => .split entry next)
      else
        (gate, code.modify gate fun _ => .counted lower upper entry next)

def compile (pattern : String) (extended insensitive : Bool) (emacs : Bool := false) :
    Except String Program := do
  let (expr, groups) ← parse pattern extended insensitive emacs
  let (entry, code) := emit expr 0 #[.accept]
  let mut references : List Nat := []
  for op in code do
    if let .reference slot _ := op then
      unless references.contains slot do references := slot :: (slot + 1) :: references
  return { code, entry, insensitive, references, multiline := emacs, captures := min captureLimit groups }

#guard (compile "(a)(b)(c)(d)(e)(f)(g)(h)(i)(j)\\9" true false).toOption.map (·.captures) == some 9

private def wordAt (input : ByteArray) (i : Nat) : Bool :=
  if h : i < input.size then word input[i] else false

private def holds (input : ByteArray) (i limit : Nat) (multiline : Bool) (kind : Anchor) : Bool :=
  let before := i > 0 && wordAt input (i - 1)
  let after := i < limit && wordAt input i
  match kind with
  | .beginLine => i == 0 || (multiline && input[i - 1]? == some 10)
  | .endLine => i == limit || (multiline && input[i]? == some 10)
  | .boundary => before != after
  | .nonBoundary => before == after
  | .beginWord => !before && after
  | .endWord => before && !after

private structure Counter where
  gate : Nat
  count : Nat
  start : Nat
  canExit : Bool
  history : List Nat
  deriving BEq, Hashable

private structure Thread where
  pc : Nat
  start : Nat
  slots : Array Nat
  counters : List Counter := []
  progress : Nat := 0

private structure Hit where
  start : Nat
  stop : Nat
  slots : Array Nat

/-- Keep the first path on an exact tie so captures follow branch order. -/
private def prefer (a b : Hit) : Hit :=
  if b.start < a.start ∨ (b.start = a.start ∧ a.stop < b.stop) then b else a

private theorem prefer_leftmost_longest (a b : Hit) :
    (prefer a b).start = min a.start b.start ∧
    (a.start = b.start → (prefer a b).stop = max a.stop b.stop) := by
  unfold prefer
  split <;> omega

/-- An empty iteration can supply any remaining minimum without consuming
input. Once exiting is possible, another empty iteration with unchanged
back-references cannot improve the match. Keep the consuming alternatives. -/
private def counted (t : Thread) (pos : Nat) (history : List Nat) (lower : Nat)
    (upper : Option Nat) (body next : Nat) (pending : List Thread) : List Thread := Id.run do
  let mut count := 0
  let mut canExit := lower == 0
  let mut outer := t.counters
  if let frame :: rest := t.counters then
    if frame.gate == t.pc then
      outer := rest
      count := frame.count
      let empty := frame.start == pos
      if empty && frame.canExit && frame.history == history then return pending
      canExit := empty || frame.canExit || count ≥ lower
  let pending := if canExit then { t with pc := next, counters := outer } :: pending else pending
  if upper == some count then return pending
  let advanced := if upper.isNone && canExit then 0 else count + 1
  let frame : Counter := ⟨t.pc, advanced, pos, canExit, history⟩
  return { t with pc := body, counters := frame :: outer } :: pending

/-- Ordinary instructions need one visit per input position. Distinguish
paths with different remaining interval counts or back-reference data. -/
private abbrev StateKey := Nat × List Counter × Nat × List Nat

/-- Walk byte positions in order. An earlier start has priority over any
new search at the same position. Follow non-consuming instructions before
advancing the frontier, and retain all paths that can improve the winner. -/
private def run (re : Program) (input : ByteArray) (offset : Nat) (anchored : Bool)
    (limit : Nat := input.size) : Option Hit := Id.run do
  let missing := input.size + 1
  let initial := Array.replicate (2 * re.captures) missing
  let mut marks := Array.replicate re.code.size 0
  let mut arriving : List Thread := []
  let mut best : Option Hit := none
  for pos in [offset:limit + 1] do
    if best.isNone && (!anchored || pos == offset) then
      arriving := { pc := re.entry, start := pos, slots := initial } :: arriving
    let mut pending := arriving.reverse
    arriving := []
    let mut seen : Std.HashSet StateKey := {}
    while !pending.isEmpty do
      let t :: rest := pending | break
      pending := rest
      if best.any (fun hit => t.start > hit.start) then continue
      -- Captures used only for rendering do not affect which paths can succeed.
      let history := re.references.map fun i => (t.slots[i]?).getD missing
      if !history.isEmpty || !t.counters.isEmpty then
        let key := (t.pc, t.counters, t.progress, history)
        if seen.contains key then continue
        seen := seen.insert key
      else
        if h : t.pc < marks.size then
          if marks[t.pc] == pos + 1 then continue
          marks := marks.set t.pc (pos + 1) h
        else continue
      let some op := re.code[t.pc]? | continue
      match op with
      | .accept =>
        let hit : Hit := ⟨t.start, pos, t.slots⟩
        best := some (match best with | none => hit | some old => prefer old hit)
      | .byte test next =>
        if pos == limit then continue
        if h : pos < input.size then
          if test input[pos] then arriving := { t with pc := next } :: arriving
      | .anchor kind next =>
        if holds input pos limit re.multiline kind then pending := { t with pc := next } :: pending
      | .save slot next =>
        if h : slot < t.slots.size then
          pending := { t with pc := next, slots := t.slots.set slot pos h } :: pending
      | .split first second =>
        pending := { t with pc := first } :: { t with pc := second } :: pending
      | .counted lower upper body next =>
        pending := counted t pos history lower upper body next pending
      | .reference slot next =>
        let some a := t.slots[slot]? | continue
        let some b := t.slots[slot + 1]? | continue
        if b == missing || a > b then continue
        if a == b then
          pending := { t with pc := next } :: pending
        else
          if pos == limit then continue
          let some expected := input[a + t.progress]? | continue
          let some actual := input[pos]? | continue
          if fold re.insensitive expected != fold re.insensitive actual then continue
          let t := if a + t.progress + 1 == b then { t with pc := next, progress := 0 }
            else { t with progress := t.progress + 1 }
          arriving := t :: arriving
    if arriving.isEmpty && (anchored || best.isSome) then break
  return best

/-- A back-reference can depend on the exact start of a capture. Search one
start at a time in that case to avoid retaining histories for later starts. -/
private def search (re : Program) (input : ByteArray) (offset : Nat) : Option Hit := Id.run do
  if re.references.isEmpty then return run re input offset false
  for start in [offset:input.size + 1] do
    if let some hit := run re input start true then return some hit
  return none

/-- Group zero is followed by pairs of absolute byte offsets. A group that
did not participate expands as an empty slice. -/
private def bounds (input : ByteArray) : Option Hit → Array Nat
  | none => #[]
  | some hit =>
    #[hit.start, hit.stop] ++ hit.slots.map (fun p => if p ≤ input.size then p else 0)

def Program.find (re : Program) (input : ByteArray) (offset : Nat) : Array Nat :=
  bounds input (search re input offset)

/-- Return the longest match starting at byte zero, with the same capture
offsets as `find`. A failed prefix never starts a search further on. -/
def Program.matchPrefix (re : Program) (input : ByteArray) : Array Nat :=
  bounds input (run re input 0 true)

/-- Match at one absolute byte offset within a prefix. Bounding the search
preserves the preceding context for anchors without copying the prefix. -/
def Program.matchEnd? (re : Program) (input : ByteArray) (start limit : Nat) : Option Nat :=
  (run re input start true (min input.size limit)).map (·.stop)

#guard match compile "^a+$" false false (emacs := true) with
  | .ok re => re.matchEnd? "x\naaab".toUTF8 2 5 == some 5 &&
      re.matchEnd? "x\naaab".toUTF8 2 6 == none
  | .error _ => false

def Program.matches (re : Program) (input : ByteArray) : Bool :=
  (run re input 0 true).any fun hit => hit.stop == input.size

#guard match compile "^(abc|abcde)|z$" true false with
  | .ok re => re.find "abcdez".toUTF8 0 == #[0, 5, 0, 5] &&
      re.find "abcdez".toUTF8 1 == #[5, 6, 0, 0]
  | .error _ => false
#guard match compile "\\(a\\+\\)\\1" false false with
  | .ok re => re.find "xaaaaa".toUTF8 0 == #[1, 5, 1, 3] &&
      (re.matchPrefix "xaaaaa".toUTF8).isEmpty &&
      re.matchPrefix "aaaaa".toUTF8 == #[0, 4, 0, 2]
  | .error _ => false
#guard match compile "^(ab{1,2}){2,3}$" true false with
  | .ok re => re.find "abbababb".toUTF8 0 == #[0, 8, 5, 8] &&
      !re.matches "ab".toUTF8 && !re.matches "abababab".toUTF8
  | .error _ => false
#guard match compile "(a?)*" true false with
  | .ok re => re.matches .empty && re.find "aaa".toUTF8 0 == #[0, 3, 2, 3]
  | .error _ => false
#guard match compile "((a?){32767}){32767}" true false with
  | .ok re => re.matches .empty && re.matches "a".toUTF8 && !re.matches "b".toUTF8
  | .error _ => false
#guard match compile "(^|a){2}" true false with
  | .ok re => re.matches "a".toUTF8 && !re.matches "aaa".toUTF8
  | .error _ => false
#guard match compile "^(a*)(a*)(a*)(a*)\\1$" true false with
  | .ok re => re.find "aaaaa".toUTF8 0 == #[0, 5, 0, 2, 2, 3, 3, 3, 3, 3]
  | .error _ => false
#guard match compile "\\<([[:alpha:]]+)\\>" true false with
  | .ok re => re.find "éabc1 ok!".toUTF8 2 == #[7, 9, 7, 9]
  | .error _ => false

end Lutils.PosixRegex
