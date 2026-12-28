-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Ascii
import Lutils.Shared.TextApplet

namespace Lutils.Dump

def bytesPerRow : Nat := 16
def bytesPerWord : Nat := 2
def defaultOffsetWidth : Nat := 7

private def hexByteWidth : Nat := 2
private def octalByteWidth : Nat := 3

def printableChar (byte : UInt8) : Char :=
  if Ascii.isPrintable byte then Char.ofNat byte.toNat else '.'

#guard ([31, 32, 126, 127, 128, 255] : List UInt8).map printableChar ==
  ['.', ' ', '~', '.', '.', '.']

inductive Address where
  | none | octal | decimal | hex (width : Nat)
  deriving BEq

inductive Style where
  | octBytes | hexBytes | octWords | hexWords | canonical
  deriving BEq

inductive Layout where
  | od | hexdump | hexdumpHex
  deriving BEq

inductive Radix where
  | octal | decimal | hex

private def Radix.base : Radix → Nat
  | .octal => 8
  | .decimal => 10
  | .hex => 16

private theorem Radix.div_lt (r : Radix) (n : Nat) (h : ¬ n < r.base) : n / r.base < n := by
  have large : 1 < r.base := by cases r <;> decide
  exact Nat.div_lt_self (by omega) large

private def hexLetterOffset : Nat := 'a'.toNat - 10

private def digit (d : Nat) : Char :=
  Char.ofNat ((if d < 10 then '0'.toNat else hexLetterOffset) + d)

private def digitChars (r : Radix) (n : Nat) (suffix : List Char) : List Char :=
  let chars := digit (n % r.base) :: suffix
  if _small : n < r.base then chars else digitChars r (n / r.base) chars
termination_by n
decreasing_by exact r.div_lt n _small

def digits (r : Radix) (width n : Nat) : String :=
  padLeft width '0' (String.ofList (digitChars r n []))

private def digitValue (c : Char) : Nat :=
  c.toNat - (if c < 'a' then '0'.toNat else hexLetterOffset)

private def readDigit (r : Radix) (acc : Nat) (c : Char) : Nat :=
  digitValue c + r.base * acc

private theorem read_remainder (r : Radix) (acc n : Nat) :
    readDigit r acc (digit (n % r.base)) = n % r.base + r.base * acc := by
  have inverse : ∀ d : Fin 16, digitValue (digit d.val) = d.val := by decide
  have bound : n % r.base < 16 := by cases r <;> simp only [Radix.base] <;> omega
  exact congrArg (· + r.base * acc) (inverse ⟨_, bound⟩)

private theorem read_digitChars (r : Radix) (n : Nat) (suffix : List Char) :
    (digitChars r n suffix).foldl (readDigit r) 0 = suffix.foldl (readDigit r) n := by
  rw [digitChars]
  split
  next h =>
    rw [List.foldl_cons, read_remainder, Nat.mod_eq_of_lt h, Nat.mul_zero, Nat.add_zero]
  next =>
    rw [read_digitChars r (n / r.base) _, List.foldl_cons, read_remainder, Nat.mod_add_div]
termination_by n
decreasing_by exact r.div_lt n (by assumption)

/-- Reading a field from left to right recovers its value for every minimum width. -/
private theorem digits_roundtrip (r : Radix) (width n : Nat) :
    (digits r width n).toList.foldl (readDigit r) 0 = n := by
  have zeros (k : Nat) : (List.replicate k '0').foldl (readDigit r) 0 = 0 := by
    have zero : readDigit r 0 '0' = 0 := by
      simp [readDigit, show digitValue '0' = 0 by decide]
    induction k with
    | zero => rfl
    | succ k ih => rw [List.replicate_succ, List.foldl_cons, zero, ih]
  unfold digits padLeft
  split <;> simp [zeros, read_digitChars]

def offset (address : Address) (n : Nat) : String :=
  match address with
  | .none => ""
  | .hex width => digits .hex width n
  | .decimal => digits .decimal defaultOffsetWidth n
  | .octal => digits .octal defaultOffsetWidth n

private def canonicalRow (data : ByteArray) : String := Id.run do
  let mut hex := " "
  let mut printable := ""
  let blank := TextApplet.spaces (1 + hexByteWidth)
  for i in [:bytesPerRow] do
    if i == bytesPerRow / 2 then hex := hex.push ' '
    if h : i < data.size then
      let byte := data[i]
      hex := hex ++ " " ++ digits .hex hexByteWidth byte.toNat
      printable := printable.push (printableChar byte)
    else
      hex := hex ++ blank
  return hex ++ "  |" ++ printable ++ "|"

def formatRow (style : Style) (layout : Layout) (data : ByteArray) : String := Id.run do
  if style == .canonical then return canonicalRow data
  let octal := style == .octWords || style == .octBytes
  let word := style == .octWords || style == .hexWords
  let cellBytes := if word then bytesPerWord else 1
  let width := (if octal then octalByteWidth else hexByteWidth) * cellBytes
  let gap := if layout == .hexdumpHex then "    " else " "
  let mut out := ""
  for h : i in [:data.size] do
    if word && i % bytesPerWord != 0 then continue
    let mut value := data[i].toNat
    if word then
      if hi : i + 1 < data.size then value := value + UInt8.size * data[i+1].toNat
    out := out ++ gap ++ digits (if octal then .octal else .hex) width value
  if layout != .od then
    let cells := bytesPerRow / cellBytes
    out := out ++ TextApplet.spaces (cells * (gap.length + width) - out.length)
  return out

#guard digits .hex 0 0 == "0"
#guard offset (.hex 2) 0x10af == "10af"
#guard offset .decimal 100 == "0000100"
#guard offset .octal 255 == "0000377"
#guard formatRow .octBytes .od ⟨#[0, 8, 255]⟩ == " 000 010 377"
#guard formatRow .hexWords .od ⟨#[0xcd, 0xab, 0xf]⟩ == " abcd 000f"

def display (files : List String) (style : Style) (address : Address) (verbose : Bool)
    (layout : Layout := .od) : IO Unit := do
  let mut data := ByteArray.empty
  for file in operandsOrStdin files do
    data := data.fastAppend (← readOperandBytes file)
  if data.isEmpty && layout != .od then return
  let mut last := ByteArray.empty
  let mut repeated := false
  for i in [0:data.size:bytesPerRow] do
    let row := data.extract i (i + bytesPerRow)
    if !verbose && row == last then
      if !repeated then putStr "*\n"
      repeated := true
    else
      putStr (offset address i ++ formatRow style layout row ++ "\n")
      repeated := false
      last := row
  if address != .none then putStr (offset address data.size ++ "\n")

end Lutils.Dump
