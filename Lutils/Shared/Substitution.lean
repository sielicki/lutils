-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

private opaque SedRegexImpl : NonemptyType.{0}
def SedRegex := SedRegexImpl.type
instance : Nonempty SedRegex := SedRegexImpl.property

@[extern "lu_sed_compile"] opaque sedCompile (pattern : @& String)
    (lastGroup : UInt8) (extended : Bool) : IO SedRegex
@[extern "lu_sed_find"] opaque sedFind (regex : @& SedRegex)
    (line : @& String) (start : USize) : IO (Array Nat)

inductive SedPart where
  | literal (bytes : ByteArray)
  | group (index : Nat)

def sedParts (replacement : String) : IO (Array SedPart × UInt8) := do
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
  if escaped then throw (IO.userError "trailing backslash in replacement")
  if !literal.isEmpty then parts := parts.push (.literal literal.toUTF8)
  return (parts, lastGroup.toUInt8)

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

def sedReplace (line : String) (regex : SedRegex) (parts : Array SedPart)
    (all : Bool) : IO (Option String) := do
  let input := line.toUTF8
  let mut out := ByteArray.empty
  let mut search := 0
  let mut copied := 0
  let mut matched := false
  while search ≤ input.size do
    let bounds ← sedFind regex line search.toUSize
    if bounds.isEmpty then break
    let first := bounds[0]!
    let stop := bounds[1]!
    -- Skip an empty match immediately after a substitution, and always advance.
    if !matched || stop > copied then
      out := input.copySlice copied out out.size (first - copied) false
      for part in parts do
        match part with
        | .literal bytes => out := out ++ bytes
        | .group index =>
            let start := bounds[2 * index]!
            let len := bounds[2 * index + 1]! - start
            out := input.copySlice start out out.size len false
      copied := stop
      matched := true
      if !all then break
    search := if first == stop then stop + 1 else stop
  if !matched then return none
  out := input.copySlice copied out out.size (input.size - copied) false
  let some result := String.fromUTF8? out | throw (IO.userError "invalid UTF-8 after substitution")
  return some result

end Lutils
