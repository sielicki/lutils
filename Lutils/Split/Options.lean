-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.HeadTail

namespace Lutils.Split

open TextApplet

private def defaultLinesPerFile : Nat := 1000
private def defaultSuffixWidth : Nat := 2

-- Bound the ASCII suffix to one filename component before computing its capacity.
private def maxSuffixWidth : Nat := 255

inductive Mode where
  | lines | bytes | lineBytes | chunks | lineChunks | roundRobin
  deriving BEq

def Mode.numbered (mode : Mode) : Bool :=
  mode == .chunks || mode == .lineChunks || mode == .roundRobin

inductive Alphabet where
  | letters | decimal | hex

private def Alphabet.base : Alphabet → Nat
  | .letters => 26
  | .decimal => 10
  | .hex => 16

private def Alphabet.digit (alphabet : Alphabet) (n : Nat) : Char :=
  match alphabet with
  | .letters => Char.ofNat ('a'.toNat + n)
  | _ =>
    let decimalDigits := Alphabet.base .decimal
    if n < decimalDigits then Char.ofNat ('0'.toNat + n)
    else Char.ofNat ('a'.toNat + (n - decimalDigits))

structure Names where
  stem : String := "x"
  alphabet : Alphabet := .letters
  width : Nat := defaultSuffixWidth
  autoGrow : Bool := true
  start : Nat := 0
  extra : String := ""

/-- Default suffixes widen before the last leading digit to preserve sort order.
Explicit widths and starting values use consecutive fixed-width suffixes. -/
def Names.path (names : Names) (index : Nat) : Except String String := do
  let base := names.alphabet.base
  let mut stem := names.stem
  let mut width := names.width
  let mut n := names.start + index
  if names.autoGrow then
    -- Reserve the last leading digit for the next group, so yz is followed by zaaa.
    let reservedDigit := base - 1
    let mut groupSize := reservedDigit * base ^ (defaultSuffixWidth - 1)
    for _ in [:index] do
      if n < groupSize then break
      stem := stem.push (names.alphabet.digit reservedDigit)
      n := n - groupSize
      groupSize := groupSize * base
      width := width + 1
  let mut suffix := []
  for _ in [:width] do
    suffix := names.alphabet.digit (n % base) :: suffix
    n := n / base
  if n != 0 then throw "output suffixes exhausted"
  return stem ++ String.ofList suffix ++ names.extra

structure Options where
  mode : Mode
  count : Nat
  input : String
  names : Names
  separator : UInt8
  elide : Bool

private def startValue (alphabet : Alphabet) (raw : String) : Except String Nat := do
  let mut n := 0
  for c in raw.toList do
    let d := "0123456789abcdef".toList.idxOf c
    if d >= alphabet.base then throw "invalid suffix start"
    n := n * alphabet.base + d
  return n

private def sizeMode (key raw : String) : Except String (Mode × Nat) := do
  if key == "-n" || key == "--number" then
    match raw.splitOn "/" with
    | [n] => return (.chunks, ← parseNatural n)
    | ["l", n] => return (.lineChunks, ← parseNatural n)
    | ["r", n] => return (.roundRobin, ← parseNatural n)
    | _ => throw "invalid chunk specification"
  if key == "-l" || key == "--lines" then return (.lines, ← parseNatural raw)
  let mode := if key == "-C" || key == "--line-bytes" then Mode.lineBytes else Mode.bytes
  match parseCount "bytes" raw with
  | .ok (.plain n) | .ok (.plus n) => return (mode, n)
  | _ => throw "invalid split size"

private def separatorByte (raw : String) : Except String UInt8 :=
  if raw == "\\0" then .ok 0
  else match raw.toUTF8.toList with
    | [byte] => .ok byte
    | _ => .error "expected a single-byte separator"

def parse (args : List String) : Except String Options := do
  let opts ← cli% args [
    "-l" : required, "--lines" : required, "-b" : required, "--bytes" : required,
    "-C" : required, "--line-bytes" : required, "-n" : required, "--number" : required,
    "-t" : required, "--separator" : required, "-e", "--elide-empty-files",
    "-a" : required, "--suffix-length" : required, "--additional-suffix" : required,
    "-d", "--numeric-suffixes" : optional, "-x", "--hex-suffixes" : optional]
  if opts.operands.length > 2 then throw "expected [FILE [PREFIX]]"
  let mut size : Option (Mode × Nat) := none
  let mut separator : Option UInt8 := none
  let mut width := 0
  let mut extra := ""
  let mut alphabet := if opts.has "-x" || opts.has "--hex-suffixes" then Alphabet.hex
    else if opts.has "-d" || opts.has "--numeric-suffixes" then Alphabet.decimal else Alphabet.letters
  let mut fromValue : Option Nat := none
  for (key, raw) in opts.options.reverse do
    match key with
    | "-a" | "--suffix-length" => width ← parseNatural raw
    | "--additional-suffix" =>
      if raw.contains '/' then throw "suffix contains directory separator"
      extra := raw
    | "--numeric-suffixes" | "--hex-suffixes" =>
      alphabet := if key == "--hex-suffixes" then .hex else .decimal
      fromValue := some (← startValue alphabet raw)
    | "-t" | "--separator" =>
      let byte ← separatorByte raw
      if separator.isSome && separator != some byte then throw "conflicting separators"
      separator := some byte
    | _ =>
      if size.isSome then throw "conflicting split modes"
      size := some (← sizeMode key raw)
  let (mode, count) := size.getD (.lines, defaultLinesPerFile)
  if count == 0 then throw "split size must be positive"
  let start := fromValue.getD 0
  let autoGrow := width == 0 && fromValue.isNone && !mode.numbered
  if mode.numbered then
    let last := count - 1 + (if start < count then start else 0)
    let needed := (Nat.toDigits alphabet.base last).length
    if width == 0 then width := max defaultSuffixWidth needed
    if width < needed then throw "suffix length too short for chunk count"
  if width == 0 then width := defaultSuffixWidth
  if width > maxSuffixWidth || start >= alphabet.base ^ width then throw "invalid suffix length"
  let stem := (opts.operands.drop 1).headD "x"
  let names : Names := { stem, alphabet, width, autoGrow, start, extra }
  let input := opts.operands.headD "-"
  let elide := opts.has "-e" || opts.has "--elide-empty-files"
  return { mode, count, names, input, separator := separator.getD '\n'.toNat.toUInt8, elide }

#guard (Names.path {} 649).toOption == some "xyz"
#guard (Names.path {} 650).toOption == some "xzaaa"
#guard (Names.path { alphabet := .decimal } 90).toOption == some "x9000"
#guard (Names.path { width := 1, autoGrow := false } 26).toOption.isNone
#guard (parse ["-a255"]).toOption.isSome
#guard (parse ["-a256"]).toOption.isNone
#guard ((parse ["-l2", "--numeric-suffixes=7", "--additional-suffix=.txt"]).toOption.bind
  (fun opts => (opts.names.path 1).toOption)) == some "x08.txt"
#guard (parse ["--additional-suffix=../bad"]).toOption.isNone
#guard (parse ["-b2", "-l1"]).toOption.isNone
#guard (parse ["-n0"]).toOption.isNone
#guard (parse ["-t::"]).toOption.isNone

end Lutils.Split
