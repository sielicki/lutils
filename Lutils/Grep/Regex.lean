-- SPDX-License-Identifier: Apache-2.0
/- A small pure byte-oriented regular-expression matcher. -/
import Lutils.Shared.Common

namespace Lutils

inductive GrepAtom where
  | literal (byte : UInt8)
  | any
  | bracket (bytes : List UInt8) (inverted : Bool)
  | begin
  | finish

inductive GrepRepeat where
  | once | optional | many | some

structure GrepPiece where
  atom : GrepAtom
  repetition : GrepRepeat := .once

structure GrepRegex where
  startAnchor : Bool := false
  endAnchor : Bool := false
  pieces : List GrepPiece := []

def GrepAtom.accepts (atom : GrepAtom) (byte : UInt8) : Bool :=
  match atom with
  | .literal expected => byte == expected
  | .any => true
  | .bracket bytes inverted => bytes.contains byte != inverted
  | .begin | .finish => false

theorem GrepAtom.literal_accepts_self (byte : UInt8) :
    (GrepAtom.literal byte).accepts byte = true := by
  simp [GrepAtom.accepts]

private def grepRange (first last : UInt8) : List UInt8 :=
  if first.toNat ≤ last.toNat then
    (List.range (last.toNat - first.toNat + 1)).map fun n => UInt8.ofNat (first.toNat + n)
  else []

private def grepClassBytes : List UInt8 → List UInt8
  | a :: dash :: b :: rest =>
    if dash == '-'.toNat.toUInt8 then grepRange a b ++ grepClassBytes rest
    else a :: grepClassBytes (dash :: b :: rest)
  | bytes => bytes

/-- Scanning a character class partitions the input without losing bytes. -/
theorem grepClass_span (bytes : List UInt8) :
    let parts := bytes.span (· != ']'.toNat.toUInt8)
    parts.1 ++ parts.2 = bytes := by
  let p := fun b : UInt8 => b != ']'.toNat.toUInt8
  have loop (xs acc : List UInt8) :
      (List.span.loop p xs acc).1 ++ (List.span.loop p xs acc).2 = acc.reverse ++ xs := by
    induction xs generalizing acc with
    | nil => simp [List.span.loop]
    | cons x xs ih =>
      cases h : p x <;> simp [List.span.loop, h, ih]
  simpa [List.span, p] using loop bytes []

/-- A successful class consumes at least its closing bracket. -/
private def grepBracket (bytes : List UInt8) (glob : Bool := false) :
    Except String (GrepAtom × {tail : List UInt8 // tail.length < bytes.length}) :=
  let inverted := bytes.head? == some '^'.toNat.toUInt8 ||
    (glob && bytes.head? == some '!'.toNat.toUInt8)
  let body := if inverted then bytes.drop 1 else bytes
  match h : body.span (· != ']'.toNat.toUInt8) with
  | (_, []) => .error "Unmatched ["
  | (members, _ :: rest) =>
    have shorter : rest.length < bytes.length := by
      have size := congrArg List.length (grepClass_span body)
      rw [h] at size
      simp only [List.length_append, List.length_cons] at size
      have : body.length ≤ bytes.length := by unfold body; split <;> simp
      omega
    .ok (.bracket (grepClassBytes members) inverted, ⟨rest, shorter⟩)

private def setRepeat (reversed : List GrepPiece) (repetition : GrepRepeat) : List GrepPiece :=
  match reversed with
  | [] => [⟨.literal '*'.toNat.toUInt8, .once⟩]
  | piece :: tail => { piece with repetition } :: tail

/-- These operators are escaped in BRE and unescaped in ERE. A byte
outside this set stays literal, including arbitrary non-UTF-8 bytes. -/
private def grepOperator (reversed : List GrepPiece) (byte : UInt8) :
    Except String (List GrepPiece) :=
  match Char.ofNat byte.toNat with
  | '+' => .ok (setRepeat reversed .some)
  | '?' => .ok (setRepeat reversed .optional)
  | '(' | ')' | '|' | '{' => .error "unsupported regular expression construct"
  | _ => .ok (⟨.literal byte, .once⟩ :: reversed)

private def grepEscape (extended : Bool) (reversed : List GrepPiece) (byte : UInt8) :
    Except String (List GrepPiece) :=
  -- Backreferences are unsupported in both modes. An escaped zero is literal.
  let c := Char.ofNat byte.toNat
  if '1' ≤ c && c ≤ '9' then .error "unsupported regular expression construct"
  else if extended then .ok (⟨.literal byte, .once⟩ :: reversed)
  else grepOperator reversed byte

/-- Parse the supported single-branch BRE/ERE operators into a typed program. -/
def grepCompileRegex (extended : Bool) (pattern : ByteArray) : Except String GrepRegex := do
  let bytes := pattern.toList
  let startAnchor := bytes.head? == some '^'.toNat.toUInt8
  let bytes := if startAnchor then bytes.drop 1 else bytes
  let endAnchor := bytes.getLast? == some '$'.toNat.toUInt8
  let bytes := if endAnchor then bytes.dropLast else bytes
  let pieces ← go [] bytes
  return { startAnchor := startAnchor, endAnchor := endAnchor, pieces := pieces.reverse }
where
  go (reversed : List GrepPiece) : List UInt8 → Except String (List GrepPiece)
    | [] => .ok reversed
    | byte :: rest =>
      match Char.ofNat byte.toNat with
      | '\\' =>
        match rest with
        | [] => .ok (⟨.literal byte, .once⟩ :: reversed)
        | escaped :: tail => do go (← grepEscape extended reversed escaped) tail
      | '[' =>
        match grepBracket rest with
        | .error msg => .error msg
        | .ok (atom, ⟨tail, _⟩) => go (⟨atom, .once⟩ :: reversed) tail
      | '.' => go (⟨.any, .once⟩ :: reversed) rest
      | '*' => go (setRepeat reversed .many) rest
      | c =>
        if !extended then go (⟨.literal byte, .once⟩ :: reversed) rest
        else if c == '^' then go (⟨.begin, .once⟩ :: reversed) rest
        else if c == '$' then go (⟨.finish, .once⟩ :: reversed) rest
        else do go (← grepOperator reversed byte) rest
  termination_by bytes => bytes.length
  decreasing_by all_goals simp <;> omega

/-- File filters are anchored shell globs, independently of the syntax
chosen for matching input records. -/
def grepCompileGlobBytes (pattern : ByteArray) : GrepRegex := Id.run do
  let mut pieces : List GrepPiece := []
  let mut rest := pattern.toList
  repeat
    let byte :: tail := rest | break
    rest := tail
    match Char.ofNat byte.toNat, tail with
    | '*', _ =>
      pieces := ⟨.any, .many⟩ :: pieces
      rest := tail.dropWhile (· == byte)
    | '?', _ => pieces := ⟨.any, .once⟩ :: pieces
    | '\\', escaped :: more =>
      pieces := ⟨.literal escaped, .once⟩ :: pieces
      rest := more
    | '[', _ =>
      match grepBracket tail (glob := true) with
      | .ok (atom, more) =>
        pieces := ⟨atom, .once⟩ :: pieces
        rest := more.val
      | .error _ => pieces := ⟨.literal byte, .once⟩ :: pieces
    | _, _ => pieces := ⟨.literal byte, .once⟩ :: pieces
  return { startAnchor := true, endAnchor := true, pieces := pieces.reverse }

def grepCompileGlob (pattern : String) : GrepRegex :=
  grepCompileGlobBytes pattern.toUTF8

/-- Every position reachable by repeatedly consuming one atom. -/
def grepReachable (atom : GrepAtom) (line : ByteArray) (start : Nat) : List Nat := Id.run do
  let mut positions := [start]
  let mut active := true
  for h : i in [start:line.size] do
    if active then
      if atom.accepts line[i] then positions := (i + 1) :: positions
      else active := false
  return positions

/-- The matcher recurses structurally on the pattern, never on input size. -/
def grepMatchPieces (pieces : List GrepPiece) (line : ByteArray) (offset : Nat)
    (endAnchor : Bool) : Bool :=
  match pieces with
  | [] => !endAnchor || offset == line.size
  | piece :: tail =>
    match piece.atom with
    | .begin => offset == 0 && grepMatchPieces tail line offset endAnchor
    | .finish => offset == line.size && grepMatchPieces tail line offset endAnchor
    | atom =>
      let positions := grepReachable atom line offset
      let candidates := match piece.repetition with
        | .once => if positions.length > 1 then [offset + 1] else []
        | .optional => if positions.length > 1 then [offset, offset + 1] else [offset]
        | .many => positions
        | .some => positions.filter (· > offset)
      candidates.any fun next => grepMatchPieces tail line next endAnchor

def GrepRegex.matches (regex : GrepRegex) (line : ByteArray) : Bool :=
  if regex.startAnchor then grepMatchPieces regex.pieces line 0 regex.endAnchor
  else (List.range (line.size + 1)).any fun start =>
    grepMatchPieces regex.pieces line start regex.endAnchor

/-- Search with a predicate on match bounds, used for word boundaries. -/
def GrepRegex.matchesBounds (regex : GrepRegex) (line : ByteArray)
    (eligible : Nat → Nat → Bool) : Bool := Id.run do
  for start in [:line.size + 1] do
    if !regex.startAnchor || start == 0 then
      for stop in [start:line.size + 1] do
        if (!regex.endAnchor || stop == line.size) && eligible start stop &&
            grepMatchPieces regex.pieces (line.extract 0 stop) start true then
          return true
  return false

/-- Leftmost, longest positive-length match at or after `from`. -/
def GrepRegex.findPositive (regex : GrepRegex) (line : ByteArray)
    (fromOffset : Nat) : Option (Nat × Nat) := Id.run do
  for start in [fromOffset:line.size] do
    if !regex.startAnchor || start == 0 then
      for length in [:line.size - start] do
        let stop := line.size - length
        if start < stop && (!regex.endAnchor || stop == line.size) &&
            grepMatchPieces regex.pieces (line.extract 0 stop) start true then
          return some (start, stop)
  return none

#guard match grepCompileRegex true "^[a-c]+[^x]$".toUTF8 with
  | .ok regex => regex.matches "abc!".toUTF8 && !regex.matches "abcx".toUTF8
  | .error _ => false
#guard match grepCompileRegex false "^[a-c]\\+d$".toUTF8 with
  | .ok regex => regex.matches "bad".toUTF8 && !regex.matches "d".toUTF8
  | .error _ => false
#guard match grepCompileRegex true "[a-z][^".toUTF8 with
  | .error msg => msg == "Unmatched ["
  | .ok _ => false
#guard match grepCompileRegex false "^a+?\\0$".toUTF8 with
  | .ok regex => regex.matches "a+?0".toUTF8 && !regex.matches "a0".toUTF8
  | .error _ => false
#guard match grepCompileRegex true "^a\\+\\?b?$".toUTF8 with
  | .ok regex => regex.matches "a+?".toUTF8 && regex.matches "a+?b".toUTF8
  | .error _ => false
#guard match grepCompileRegex false "\\(".toUTF8, grepCompileRegex true "(".toUTF8 with
  | .error a, .error b => a == "unsupported regular expression construct" && a == b
  | _, _ => false
#guard match grepCompileRegex false "\\1".toUTF8, grepCompileRegex true "\\9".toUTF8 with
  | .error a, .error b => a == "unsupported regular expression construct" && a == b
  | _, _ => false
#guard match grepCompileRegex true "^[!a]$".toUTF8 with
  | .ok regex => regex.matches "!".toUTF8 && !regex.matches "b".toUTF8
  | .error _ => false
#guard match grepCompileRegex true (ByteArray.mk #[0xff, 0]) with
  | .ok regex => regex.matches (ByteArray.mk #[0xff, 0]) && !regex.matches (ByteArray.mk #[0xfe, 0])
  | .error _ => false
#guard (grepCompileGlob "[!a]x").matches "bx".toUTF8
#guard (grepCompileGlob "[!a").matches "[!a".toUTF8
#guard (grepCompileGlob "**?\\*\\").matches "abc*\\".toUTF8
#guard (grepCompileGlobBytes (ByteArray.mk #[0xff])).matches (ByteArray.mk #[0xff])

theorem grepMatchPieces_empty (line : ByteArray) (offset : Nat) :
    grepMatchPieces [] line offset false = true := by
  simp [grepMatchPieces]

end Lutils
