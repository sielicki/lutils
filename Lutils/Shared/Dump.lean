import Lutils.Shared.TextApplet

namespace Lutils.Dump

inductive Address where
  | none | octal | decimal | hex
  deriving BEq

inductive Style where
  | octBytes | hexBytes | octWords | hexWords | canonical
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

private def offset (address : Address) (style : Style) (n : Nat) : String :=
  match address with
  | .none => ""
  | .hex => digits 16 (if style == .canonical then 8 else 7) n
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

private def formatRow (style : Style) (data : ByteArray) : String := Id.run do
  if style == .canonical then return canonicalRow data
  let octal := style == .octWords || style == .octBytes
  let word := style == .octWords || style == .hexWords
  let width := (if octal then 3 else 2) * (if word then 2 else 1)
  let mut out := ""
  for h : i in [:data.size] do
    if word && i % 2 == 1 then continue
    let mut value := data[i].toNat
    if word then
      if hi : i + 1 < data.size then value := value + 256 * data[i+1].toNat
    out := out ++ " " ++ digits (if octal then 8 else 16) width value
  return out

def display (files : List String) (style : Style) (address : Address) (verbose : Bool) : IO Unit := do
  let mut data := ByteArray.empty
  for file in operandsOrStdin files do
    data := data.fastAppend (← readOperandBytes file)
  let mut last := ByteArray.empty
  let mut repeated := false
  for i in [0:data.size:16] do
    let row := data.extract i (i + 16)
    if !verbose && row == last then
      if !repeated then putStr "*\n"
      repeated := true
    else
      putStr (offset address style i ++ formatRow style row ++ "\n")
      repeated := false
      last := row
  if address != .none then putStr (offset address style data.size ++ "\n")

end Lutils.Dump
