-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils.Dump

inductive Address where
  | none | octal | decimal | hex (width : Nat)
  deriving BEq

inductive Style where
  | octBytes | hexBytes | octWords | hexWords | canonical
  deriving BEq

inductive Layout where
  | od | hexdump | hexdumpHex
  deriving BEq

private def digits (base width n : Nat) : String := Id.run do
  let mut num := n
  let mut chars := []
  repeat
    let digit := num % base
    chars := Char.ofNat ((if digit < 10 then 48 else 87) + digit) :: chars
    num := num / base
    if num == 0 then break
  return padLeft width '0' (String.ofList chars)

private def offset (address : Address) (n : Nat) : String :=
  match address with
  | .none => ""
  | .hex width => digits 16 width n
  | .decimal => digits 10 7 n
  | .octal => digits 8 7 n

private def canonicalRow (data : ByteArray) : String := Id.run do
  let mut hex := " "
  let mut printable := ""
  for i in [:16] do
    if i == 8 then hex := hex.push ' '
    if h : i < data.size then
      let n := data[i].toNat
      hex := hex ++ " " ++ digits 16 2 n
      printable := printable.push (if 32 ≤ n && n < 127 then Char.ofNat n else '.')
    else
      hex := hex ++ "   "
  return hex ++ "  |" ++ printable ++ "|"

private def formatRow (style : Style) (layout : Layout) (data : ByteArray) : String := Id.run do
  if style == .canonical then return canonicalRow data
  let octal := style == .octWords || style == .octBytes
  let word := style == .octWords || style == .hexWords
  let width := (if octal then 3 else 2) * (if word then 2 else 1)
  let gap := if layout == .hexdumpHex then "    " else " "
  let mut out := ""
  for h : i in [:data.size] do
    if word && i % 2 == 1 then continue
    let mut value := data[i].toNat
    if word then
      if hi : i + 1 < data.size then value := value + 256 * data[i+1].toNat
    out := out ++ gap ++ digits (if octal then 8 else 16) width value
  if layout != .od then
    let cells := if word then 8 else 16
    out := out ++ TextApplet.spaces (cells * (gap.length + width) - out.length)
  return out

def display (files : List String) (style : Style) (address : Address) (verbose : Bool)
    (layout : Layout := .od) : IO Unit := do
  let mut data := ByteArray.empty
  for file in operandsOrStdin files do
    data := data.fastAppend (← readOperandBytes file)
  if data.isEmpty && layout != .od then return
  let mut last := ByteArray.empty
  let mut repeated := false
  for i in [0:data.size:16] do
    let row := data.extract i (i + 16)
    if !verbose && row == last then
      if !repeated then putStr "*\n"
      repeated := true
    else
      putStr (offset address i ++ formatRow style layout row ++ "\n")
      repeated := false
      last := row
  if address != .none then putStr (offset address data.size ++ "\n")

end Lutils.Dump
