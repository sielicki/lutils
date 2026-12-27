-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Regex

namespace Lutils

abbrev SedRegex := PosixRegex.Program

def sedCompile (pattern : String) (lastGroup : Nat) (extended : Bool) (insensitive : Bool := false) :
    Except String SedRegex := do
  let regex ← PosixRegex.compile pattern extended insensitive
  if lastGroup > regex.captures then throw "invalid back-reference in substitution"
  return regex

def sedFind (regex : SedRegex) (input : ByteArray) (start : Nat) :
    Except String (Array Nat) :=
  if input.size > 2147483647 || start > input.size then .error "invalid regex search range"
  else .ok (regex.find input start)

inductive SedPart where
  | literal (bytes : ByteArray)
  | group (index : Nat)

inductive SedCase where
  | keep | upper | lower
  deriving BEq

/-- Each case control starts a section. A one-character override applies
to the first byte actually emitted, even after empty captures. -/
structure SedSection where
  first : SedCase := .keep
  rest : SedCase := .keep
  parts : Array SedPart := #[]

private def SedSection.control (s : SedSection) : Char → Option SedSection
  | 'U' => some { first := .upper, rest := .upper }
  | 'L' => some { first := .lower, rest := .lower }
  | 'u' => some { first := .upper, rest := s.rest }
  | 'l' => some { first := .lower, rest := s.rest }
  | 'E' => some {}
  | _ => none

def sedSections (replacement : String) (controls : Bool := true) :
    Except String (Array SedSection × Nat) := do
  let mut sections := #[]
  let mut current : SedSection := {}
  let mut literal := ""
  let mut escaped := false
  let mut lastGroup := 0
  for c in replacement.toList do
    if !escaped && c == '\\' then
      escaped := true
      continue
    let control := if controls && escaped then current.control c else none
    if control.isSome || (!escaped && c == '&') || (escaped && c.isDigit) then
      if !literal.isEmpty then
        current := { current with parts := current.parts.push (.literal literal.toUTF8) }
        literal := ""
      if let some next := control then
        if !current.parts.isEmpty then sections := sections.push current
        current := next
      else
        let index := if escaped then c.toNat - '0'.toNat else 0
        current := { current with parts := current.parts.push (.group index) }
        lastGroup := max lastGroup index
    else
      let value := if !escaped then c else match c with
        | 'n' => '\n'
        | 't' => '\t'
        | 'r' => '\r'
        | _ => c
      literal := literal.push value
    escaped := false
  if escaped then throw "trailing backslash in replacement"
  if !literal.isEmpty then
    current := { current with parts := current.parts.push (.literal literal.toUTF8) }
  return (sections.push current, lastGroup)

/-- Archive transformations retain their original replacement syntax. -/
def sedParts (replacement : String) : Except String (Array SedPart × Nat) := do
  let (sections, lastGroup) ← sedSections replacement false
  return ((sections[0]?.map (·.parts)).getD #[], lastGroup)

/-- Consume one delimited field. Command separators inside a field are data. -/
def sedField (delim : Char) (chars : List Char) : Except String (String × List Char) :=
  go "" chars
where
  go (field : String) : List Char → Except String (String × List Char)
    | [] => .error "unterminated expression"
    | '\\' :: c :: rest =>
      let field := if c == delim then field else field.push '\\'
      go (field.push c) rest
    | c :: rest => if c == delim then .ok (field, rest) else go (field.push c) rest

#guard (sedField '/' "a\\/b;\\1/g".toList).toOption == some ("a/b;\\1", ['g'])
#guard (sedField '/' "a\\/".toList).toOption.isNone
#guard (sedField '!' ['!', 'g']).toOption == some ("", ['g'])

/-- Group zero is the whole match. Each group occupies a pair of byte offsets. -/
def SedPart.expand (input : ByteArray) (bounds : Array Nat) : SedPart → ByteArray
  | .literal bytes => bytes
  | .group i => input.extract bounds[2 * i]! bounds[2 * i + 1]!

@[inline] private def appendSlice (input out : ByteArray) (start stop : Nat) : ByteArray :=
  input.copySlice start out out.size (stop - start) false

private theorem appendSlice_spec (input out : ByteArray) (start stop : Nat) :
    appendSlice input out start stop = out ++ input.extract start stop := by
  apply ByteArray.ext
  rw [ByteArray.data_append, ByteArray.extract]
  have tail (n : Nat) : out.data.extract (out.data.size + n) out.data.size = #[] :=
    Array.extract_eq_empty_of_le (by simp)
  simp [appendSlice, ByteArray.copySlice, ← ByteArray.size_data, tail]

@[inline] private def appendPart (input : ByteArray) (bounds : Array Nat) (out : ByteArray) :
    SedPart → ByteArray
  | .literal bytes => out ++ bytes
  | .group i => appendSlice input out bounds[2 * i]! bounds[2 * i + 1]!

/-- Append a replacement directly to the output buffer without allocating capture slices. -/
def sedExpand (input : ByteArray) (bounds : Array Nat) (parts : Array SedPart)
    (out : ByteArray) : ByteArray :=
  parts.foldl (appendPart input bounds) out

theorem sedExpand_spec (input : ByteArray) (bounds : Array Nat) (parts : Array SedPart)
    (out : ByteArray) :
    sedExpand input bounds parts out =
      out ++ parts.toList.foldr (fun part acc => part.expand input bounds ++ acc) ByteArray.empty := by
  rw [sedExpand, ← Array.foldl_toList]
  induction parts.toList generalizing out with
  | nil => simp
  | cons part rest ih =>
    rw [List.foldl_cons, ih, List.foldr_cons]
    cases part <;> simp only [appendPart, appendSlice_spec, SedPart.expand, ByteArray.append_assoc]

/-- Replacing a match by `&` preserves all input through the end of the match. -/
theorem sedExpand_whole (input out : ByteArray) (bounds : Array Nat) (copied : Nat)
    (h₁ : copied ≤ bounds[0]!) (h₂ : bounds[0]! ≤ bounds[1]!) :
    sedExpand input bounds #[.group 0] (out ++ input.extract copied bounds[0]!) =
      out ++ input.extract copied bounds[1]! := by
  rw [sedExpand_spec]
  change out ++ input.extract copied bounds[0]! ++
    (input.extract bounds[0]! bounds[1]! ++ ByteArray.empty) = _
  rw [ByteArray.append_empty, ByteArray.append_assoc,
    ← ByteArray.extract_eq_extract_append_extract _ h₁ h₂]

#guard match sedParts "\\2\\1=\\&\\t&\\3" with
  | .ok (parts, lastGroup) =>
    lastGroup == 3 && sedExpand "xéaz".toUTF8 #[1, 4, 1, 3, 3, 4, 0, 0] parts "x".toUTF8 ==
      "xaé=&\téa".toUTF8
  | .error _ => false
#guard (sedParts "unfinished\\").toOption.isNone
#guard match sedParts "\\U&" with
  | .ok (parts, _) => sedExpand "word".toUTF8 #[0, 4] parts .empty == "Uword".toUTF8
  | _ => false
#guard sedExpand "abc".toUTF8 #[1, 2] #[] "a".toUTF8 == "a".toUTF8

def SedCase.convert (mode : SedCase) (b : UInt8) : UInt8 :=
  match mode with
  | .upper => if 97 ≤ b && b ≤ 122 then b - 32 else b
  | .lower => PosixRegex.fold true b
  | .keep => b

/-- C-locale case conversion preserves every byte of a multibyte UTF-8 character. -/
theorem SedCase.convert_nonAscii (mode : SedCase) (b : UInt8) (h : 128 ≤ b.toNat) :
    mode.convert b = b := by
  have notUpper : ¬ b ≤ 90 := by
    rw [UInt8.le_iff_toNat_le]
    change ¬ b.toNat ≤ 90
    omega
  have notLower : ¬ b ≤ 122 := by
    rw [UInt8.le_iff_toNat_le]
    change ¬ b.toNat ≤ 122
    omega
  cases mode <;> simp [SedCase.convert, PosixRegex.fold, notUpper, notLower]

/-- Convert only the newly expanded bytes, without a temporary copy of large captures. -/
private def appendSection (input : ByteArray) (bounds : Array Nat) (out : ByteArray)
    (s : SedSection) : ByteArray := Id.run do
  let start := out.size
  let mut result := sedExpand input bounds s.parts out
  if s.first == .keep && s.rest == .keep then return result
  let stop := if s.rest == .keep then start + 1 else result.size
  for i in [start:stop] do
    if h : i < result.size then
      let mode := if i == start then s.first else s.rest
      result := result.set i (mode.convert result[i]) h
  return result

private def nextSearch (first stop : Nat) : Nat :=
  if first = stop then stop + 1 else stop

/-- Even an empty match at the end of the input advances past the current search. -/
private theorem nextSearch_decreases (cursor first stop size : Nat)
    (start : cursor ≤ first) (ordered : first ≤ stop) (fits : stop ≤ size) :
    size + 1 - nextSearch first stop < size + 1 - cursor := by
  unfold nextSearch
  split <;> omega

def sedReplaceSections (line : String) (regex : SedRegex) (sections : Array SedSection)
    (all : Bool) (occurrence : Nat := 1) : Except String (Option String) :=
  go line.toUTF8 0 none (occurrence - 1) none .empty
where
  finish (input : ByteArray) (copied : Option Nat) (out : ByteArray) :
      Except String (Option String) := do
    let some fromPos := copied | return none
    let some result := String.fromUTF8? (appendSlice input out fromPos input.size)
      | throw "invalid UTF-8 after substitution"
    return some result
  go (input : ByteArray) (search : Nat) (previous : Option Nat) (skip : Nat)
      (copied : Option Nat) (out : ByteArray) :
      Except String (Option String) :=
    if _inRange : search ≤ input.size then do
      let bounds ← sedFind regex input search
      if h : 1 < bounds.size then
        let first := bounds[0]'(by omega)
        let stop := bounds[1]
        if _valid : search ≤ first ∧ first ≤ stop ∧ stop ≤ input.size then
          -- Empty matches adjacent to an earlier match never consume an
          -- occurrence, even while skipping matches before the requested one.
          let eligible := previous.isNone || stop > previous.getD 0
          let emit := eligible && skip == 0
          let out := if emit then sections.foldl (appendSection input bounds)
            (appendSlice input out (copied.getD 0) first) else out
          let copied := if emit then some stop else copied
          let remaining := if eligible then skip - 1 else skip
          if emit && !all then finish input copied out
          else go input (nextSearch first stop) (some stop) remaining copied out
        else throw "invalid regex search range"
      else finish input copied out
    else finish input copied out
  termination_by input.size + 1 - search
  decreasing_by
    exact nextSearch_decreases search first stop input.size _valid.1 _valid.2.1 _valid.2.2

def sedReplace (line : String) (regex : SedRegex) (parts : Array SedPart)
    (all : Bool) : Except String (Option String) :=
  sedReplaceSections line regex #[{ parts }] all

#guard match sedCompile "(x|xx)([0-9]+)?" 2 true, sedParts "[\\2:\\1:&]" with
  | .ok regex, .ok (parts, _) =>
    (sedReplace "xx7 x" regex parts true).toOption == some (some "[7:xx:xx7] [:x:x]")
  | _, _ => false
#guard match sedCompile "\\(a*\\)" 1 false, sedParts "<\\1>" with
  | .ok regex, .ok (parts, _) =>
    (sedReplace "aab" regex parts true).toOption == some (some "<aa>b<>")
  | _, _ => false
#guard match sedCompile "(a)" 2 true with
  | .error msg => msg == "invalid back-reference in substitution"
  | .ok _ => false

end Lutils
