-- SPDX-License-Identifier: Apache-2.0
import Batteries.Data.Except
import Lutils.Shared.Common
import Lutils.Shared.TextArgs

namespace Lutils.Diff

def body (line : String) : String :=
  if line.endsWith "\n" then (line.dropEnd 1).copy else line

inductive Part where
  | literal (text : String)
  | full
  | content
  | number (conversion : Char) (width : Nat) (zero : Bool)

abbrev LineFormat := Array Part

structure Formats where
  old : LineFormat := #[.content, .literal "\n"]
  new : LineFormat := #[.content, .literal "\n"]
  common : LineFormat := #[.content, .literal "\n"]

/-- Compile the template once. Percent sequences in the input lines stay literal. -/
def parseFormat (format : String) : Except String LineFormat := do
  let mut parts : LineFormat := #[]
  let mut literal := ""
  let mut rest := format.toList
  while !rest.isEmpty do
    match rest with
    | [] => break
    | '%' :: '%' :: tail =>
      literal := literal.push '%'
      rest := tail
    | '%' :: 'c' :: '\'' :: c :: '\'' :: tail =>
      literal := literal.push c
      rest := tail
    | '%' :: spec =>
      if !literal.isEmpty then
        parts := parts.push (.literal literal)
        literal := ""
      match spec with
      | 'L' :: tail =>
        parts := parts.push .full
        rest := tail
      | 'l' :: tail =>
        parts := parts.push .content
        rest := tail
      | _ =>
        let (digits, suffix) := spec.span Char.isDigit
        let conv :: 'n' :: tail := suffix | throw "unsupported line format"
        unless "doxX".contains conv do throw "unsupported line number format"
        let width := (String.ofList digits).toNat?.getD 0
        if width > TextApplet.maxLayoutDimension then throw "field width out of range"
        parts := parts.push (.number conv width (digits.head? == some '0'))
        rest := tail
    | c :: tail =>
      literal := literal.push c
      rest := tail
  if !literal.isEmpty then parts := parts.push (.literal literal)
  return parts

def formatLine (parts : LineFormat) (line : String) (number : Nat) : String := Id.run do
  let mut out := ""
  for part in parts do
    match part with
    | .literal text => out := out ++ text
    | .full => out := out ++ line
    | .content => out := out ++ body line
    | .number conv width zero =>
      let base := if conv == 'd' then 10 else if conv == 'o' then 8 else 16
      let digits := String.ofList (Nat.toDigits base number)
      let text := if conv == 'X' then digits.toUpper else digits.toLower
      out := out ++ padLeft width (if zero then '0' else ' ') text
  return out

#guard (parseFormat "%% %03dn:%l|%L").toOption.any fun fmt =>
  formatLine fmt "%L\n" 7 == "% 007:%L|%L\n" && formatLine fmt "x" 1 == "% 001:x|x"
#guard (parseFormat "%xn%c':'%Xn").toOption.any fun fmt => formatLine fmt "" 31 == "1f:1F"
#guard (parseFormat "%1048576dn").toOption.isSome
#guard (parseFormat "%1048577dn").toOption.isNone

end Lutils.Diff
