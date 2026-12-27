-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Regex

namespace Lutils

abbrev SedRegex := PosixRegex.Program

private def compileSedPattern (pattern : String) (lastGroup : UInt8) (extended : Bool) :
    Except String SedRegex := do
  let regex ← PosixRegex.compile pattern extended false
  if lastGroup.toNat > regex.captures then throw "invalid back-reference in substitution"
  return regex

def sedCompile (pattern : String) (lastGroup : UInt8) (extended : Bool) : IO SedRegex :=
  IO.ofExcept (compileSedPattern pattern lastGroup extended)

private def sedFindBytes (regex : SedRegex) (input : ByteArray) (start : Nat) :
    Except String (Array Nat) :=
  if input.size > 2147483647 || start > input.size then .error "invalid regex search range"
  else .ok (regex.find input start)

def sedFind (regex : SedRegex) (line : String) (start : USize) : IO (Array Nat) :=
  IO.ofExcept (sedFindBytes regex line.toUTF8 start.toNat)

inductive SedPart where
  | literal (bytes : ByteArray)
  | group (index : Nat)

private def parseSedParts (replacement : String) : Except String (Array SedPart × UInt8) := do
  let mut parts : Array SedPart := #[]
  let mut literal := ""
  let mut escaped := false
  let mut lastGroup := 0
  for c in replacement.toList do
    if !escaped && c == '\\' then
      escaped := true
      continue
    if (!escaped && c == '&') || (escaped && c.isDigit) then
      if !literal.isEmpty then
        parts := parts.push (.literal literal.toUTF8)
        literal := ""
      let index := if escaped then c.toNat - '0'.toNat else 0
      parts := parts.push (.group index)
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
  if !literal.isEmpty then parts := parts.push (.literal literal.toUTF8)
  return (parts, lastGroup.toUInt8)

def sedParts (replacement : String) : IO (Array SedPart × UInt8) :=
  IO.ofExcept (parseSedParts replacement)

/-- Consume one delimited field. Command separators inside a field are data. -/
def sedField (delim : Char) (chars : List Char) : IO (String × List Char) := do
  let mut field := ""
  let mut rest := chars
  repeat
    match rest with
    | [] => throw (IO.userError "unterminated expression")
    | '\\' :: c :: tail =>
        if c != delim then field := field.push '\\'
        field := field.push c
        rest := tail
    | c :: tail =>
        if c == delim then return (field, tail)
        field := field.push c
        rest := tail
  throw (IO.userError "unterminated expression")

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

#guard match parseSedParts "\\2\\1=\\&\\t&\\3" with
  | .ok (parts, lastGroup) =>
    lastGroup == 3 && sedExpand "xéaz".toUTF8 #[1, 4, 1, 3, 3, 4, 0, 0] parts "x".toUTF8 ==
      "xaé=&\téa".toUTF8
  | .error _ => false
#guard (parseSedParts "unfinished\\").toOption.isNone
#guard sedExpand "abc".toUTF8 #[1, 2] #[] "a".toUTF8 == "a".toUTF8

private def replaceMatches (line : String) (regex : SedRegex) (parts : Array SedPart)
    (all : Bool) : Except String (Option String) := do
  let input := line.toUTF8
  let mut out := ByteArray.empty
  let mut search := 0
  let mut copied := 0
  let mut matched := false
  while search ≤ input.size do
    let bounds ← sedFindBytes regex input search
    if bounds.isEmpty then break
    let first := bounds[0]!
    let stop := bounds[1]!
    -- Skip an empty match immediately after a substitution, and always advance.
    if !matched || stop > copied then
      out := sedExpand input bounds parts (appendSlice input out copied first)
      copied := stop
      matched := true
      if !all then break
    search := if first == stop then stop + 1 else stop
  if !matched then return none
  out := appendSlice input out copied input.size
  let some result := String.fromUTF8? out | throw "invalid UTF-8 after substitution"
  return some result

def sedReplace (line : String) (regex : SedRegex) (parts : Array SedPart)
    (all : Bool) : IO (Option String) :=
  IO.ofExcept (replaceMatches line regex parts all)

#guard match compileSedPattern "(x|xx)([0-9]+)?" 2 true, parseSedParts "[\\2:\\1:&]" with
  | .ok regex, .ok (parts, _) =>
    (replaceMatches "xx7 x" regex parts true).toOption == some (some "[7:xx:xx7] [:x:x]")
  | _, _ => false
#guard match compileSedPattern "\\(a*\\)" 1 false, parseSedParts "<\\1>" with
  | .ok regex, .ok (parts, _) =>
    (replaceMatches "aab" regex parts true).toOption == some (some "<aa>b<>")
  | _, _ => false
#guard match compileSedPattern "(a)" 2 true with
  | .error msg => msg == "invalid back-reference in substitution"
  | .ok _ => false

end Lutils
