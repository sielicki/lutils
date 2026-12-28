-- SPDX-License-Identifier: Apache-2.0
/- od utility implementation. -/
import Lutils.Shared.Ascii
import Lutils.Shared.Cli
import Lutils.Shared.Dump
import Lutils.Shared.HeadTail
import Lutils.Shared.RoundUp

namespace Lutils
namespace Od

-- Byte counts for the C, S, I and L size suffixes accepted by -t.
private def charBytes : Nat := 1
private def shortBytes : Nat := 2
private def intBytes : Nat := 4
private def longBytes : Nat := 8

inductive Format where
  | chars
  | unsigned (radix : Dump.Radix) (size : Nat)

def Format.size : Format → Nat
  | .chars => charBytes
  | .unsigned _ n => n

private def parseFormat (s : String) : Except String Format := do
  if s == "c" then return .chars
  let radix : Dump.Radix ← match (s.take 1).copy with
    | "o" => pure .octal
    | "x" => pure .hex
    | "u" => pure .decimal
    | _ => throw "unsupported dump format"
  let size ← match (s.drop 1).copy with
    | "1" | "C" => pure charBytes
    | "2" | "S" => pure shortBytes
    | "4" | "I" | "" => pure intBytes
    | "8" | "L" => pure longBytes
    | _ => throw "unsupported dump format"
  return .unsigned radix size

/-- The count parser admits letters only in hex, where A through F follow 9. -/
private def countDigit (c : Char) : Nat :=
  if c.isDigit then c.toNat - '0'.toNat else 10 + (c.toLower.toNat - 'a'.toNat)

/-- Byte counts use C integer prefixes and the same scale suffixes as head. -/
private def count? (raw : String) : Option Nat := do
  let s := if raw.startsWith "+" then (raw.drop 1).copy else raw
  let hex := s.startsWith "0x" || s.startsWith "0X"
  let base := if hex then 16 else if s.startsWith "0" then 8 else 10
  let chars := if hex then (s.drop 2).copy.toList else s.toList
  let (digits, suffix) := chars.span (if hex then Char.isHexDigit else Char.isDigit)
  guard (!digits.isEmpty || (!hex && !suffix.isEmpty))
  let scale ← sizeSuffixMultiplier (String.ofList suffix)
  let mut n := if digits.isEmpty then 1 else 0
  for c in digits do
    let d := countDigit c
    guard (d < base)
    n := n * base + d
  return n * scale

private def defaultFormat : Format := .unsigned .octal shortBytes
private def defaultWidth : Nat := Dump.bytesPerRow
private def bareWidth : Nat := 32
private def hexAddressWidth : Nat := 6

structure Options where
  address : Dump.Address := .octal
  format : Format := defaultFormat
  bigEndian : Bool := false
  verbose : Bool := false
  width : Nat := defaultWidth
  warning : Option String := none
  skip : Nat := 0
  stop : Option Nat := none
  files : List String := []

open scoped TextApplet in
def parse (args : List String) : Except String Options := do
  let opts ← cli% args ["-b", "-c", "-d", "-o", "-x", "-v", "--output-duplicates",
    "-t" : required, "--format" : required, "-A" : required, "--address-radix" : required,
    "-j" : required, "--skip-bytes" : required, "-N" : required, "--read-bytes" : required,
    "-w" : optional, "--width" : optional, "--endian" : required]
  let value (short long : String) :=
    (opts.options.find? (fun p => p.1 == short || p.1 == long)).map Prod.snd
  let address : Dump.Address ← match (value "-A" "--address-radix").getD "o" with
    | "n" => pure .none
    | "o" => pure .octal
    | "x" => pure (.hex hexAddressWidth)
    | "d" => pure .decimal
    | _ => throw "invalid address base"
  let shorthand : Format :=
    if opts.has "-b" then .unsigned .octal charBytes
    else if opts.has "-x" then .unsigned .hex shortBytes
    else if opts.has "-c" then .chars
    else if opts.has "-d" then .unsigned .decimal shortBytes
    else defaultFormat
  let format := (← (value "-t" "--format").mapM parseFormat).getD shorthand
  let bigEndian ← match opts.get "--endian" "little" with
    | "big" => pure true
    | "little" => pure false
    | _ => throw "invalid byte order"
  let fallback := if opts.has "-w" || opts.has "--width" then bareWidth else defaultWidth
  let requested := (← (value "-w" "--width").mapM TextApplet.parseNatural).getD fallback
  if requested == 0 then throw "invalid width"
  let width := if requested % format.size == 0 then requested else format.size
  let warning := if requested == width then none
    else some s!"warning: invalid width {requested}; using {width} instead"
  let some skip := count? ((value "-j" "--skip-bytes").getD "0") | throw "invalid skip count"
  let stop ← (value "-N" "--read-bytes").mapM fun s => do
    let some n := count? s | throw "invalid byte count"
    return skip + n
  let verbose := opts.has "-v" || opts.has "--output-duplicates"
  return { address, format, bigEndian, width, warning, skip, stop, verbose, files := opts.operands }

private def octalByteDigits : Nat := 3

private def character (b : UInt8) : String :=
  if Ascii.isPrintable b then String.singleton (Char.ofNat b.toNat)
  else match Ascii.Control.ofByte? b with
    | some .nul => "\\0"
    | some .bel => "\\a"
    | some .bs => "\\b"
    | some .ht => "\\t"
    | some .lf => "\\n"
    | some .vt => "\\v"
    | some .ff => "\\f"
    | some .cr => "\\r"
    | _ => Dump.digits .octal octalByteDigits b.toNat

#guard [0, 1, 10, 32, 126, 127, 255].map character == ["\\0", "001", "\\n", " ", "~", "177", "377"]

/-- The accumulator consumes the most significant byte first. A little-endian
unit therefore visits its byte positions in reverse order. -/
private def bytePosition (big : Bool) (size j : Nat) : Nat :=
  if big then j else size - 1 - j

private theorem bytePosition_involution (big : Bool) (size j : Nat) (h : j < size) :
    bytePosition big size (bytePosition big size j) = j := by
  cases big
  · change size - 1 - (size - 1 - j) = j
    omega
  · rfl

/-- Zero-fill a short final unit before interpreting the byte order. -/
private def unsigned (row : ByteArray) (start size : Nat) (big : Bool) : Nat := Id.run do
  let mut n := 0
  for j in [:size] do
    let i := start + bytePosition big size j
    n := n * UInt8.size + (row.data.getD i 0).toNat
  return n

/-- A fixed field must fit the largest value of this many unsigned bytes. -/
private def unsignedWidth (radix : Dump.Radix) (size : Nat) : Nat :=
  (Dump.digits radix 0 (UInt8.size ^ size - 1)).length

private def render (opts : Options) (pos : Nat) (row : ByteArray) : String := Id.run do
  let mut text := Dump.offset opts.address pos
  match opts.format with
  | .chars =>
    for b in row do text := text ++ padLeft (octalByteDigits + 1) ' ' (character b)
  | .unsigned radix size =>
    let width := unsignedWidth radix size
    for i in [:ceilDiv row.size size] do
      let n := unsigned row (i * size) size opts.bigEndian
      let cell := match radix with
        | .decimal => padLeft width ' ' (toString n)
        | _ => Dump.digits radix width n
      text := text ++ " " ++ cell
  return text.push '\n'

/-- Limit the actual read as well as the visible slice, e.g. for a pipe
whose writer stays open after sending exactly the requested bytes. -/
def wanted (stop : Option Nat) (pos available : Nat) : Nat :=
  match stop with
  | none => available
  | some endPos => min available (endPos - pos)

def slice (skip : Nat) (stop : Option Nat) (pos : Nat) (chunk : ByteArray) : ByteArray :=
  chunk.extract (skip - pos) (wanted stop pos chunk.size)

/-- The visible bytes are exactly the intersection of this chunk with
the requested interval, even if either endpoint lies in another file. -/
theorem slice_size (skip stop pos : Nat) (chunk : ByteArray) :
    (slice skip (some stop) pos chunk).size =
      min stop (pos + chunk.size) - max pos skip := by
  rw [slice, ByteArray.size_extract]
  simp only [wanted]
  omega

structure State where
  pos : Nat := 0
  pending : ByteArray := ByteArray.empty
  previous : ByteArray := ByteArray.empty
  repeated : Bool := false

/-- Continue rows and duplicate runs across both read and operand boundaries. -/
def step (opts : Options) (state : State) (chunk : ByteArray) : State × String := Id.run do
  let pos := state.pos + wanted opts.stop state.pos chunk.size
  let data := state.pending.fastAppend (slice opts.skip opts.stop state.pos chunk)
  let rows := data.size / opts.width
  if rows == 0 then return ({ state with pos, pending := data }, "")
  let mut previous := state.previous
  let mut repeated := state.repeated
  let mut out := ""
  for i in [:rows] do
    let start := i * opts.width
    let row := data.extract start (start + opts.width)
    if !opts.verbose && row == previous then
      if !repeated then out := out ++ "*\n"
      repeated := true
    else
      out := out ++ render opts (pos - data.size + start) row
      repeated := false
      previous := row
  return (⟨pos, data.extract (rows * opts.width) data.size, previous, repeated⟩, out)

def finish (opts : Options) (state : State) : Except String String := do
  if state.pos < opts.skip then throw "cannot skip past end of combined input"
  let tail := if state.pending.isEmpty then ""
    else render opts (state.pos - state.pending.size) state.pending
  if opts.address == .none then return tail
  return tail ++ Dump.offset opts.address state.pos ++ "\n"

#guard count? "0x1b" == some 27
#guard count? "0XAF" == some 175
#guard unsignedWidth .decimal 2 == 5 && unsignedWidth .hex 8 == 16
#guard render { address := .none, format := .unsigned .hex 2 } 0 ⟨#[1, 2, 3]⟩ == " 0201 0003\n"
#guard count? "010" == some 8
#guard count? "2KiB" == some 2048
#guard (count? "08").isNone
#guard (parse []).toOption.map (·.width) == some 16
#guard (parse ["-w", "--", "-j"]).toOption.any (fun o => o.width == 32 && o.files == ["-j"])
#guard (parse ["--endian=native"]).toOption.isNone
#guard match parse ["--endian=big", "-tu2", "-Ad", "-w2", "-j1", "-N3"] with
  | .ok o =>
    let (s, a) := step o {} ⟨#[42, 1]⟩
    let (t, b) := step o s ⟨#[2, 3, 4]⟩
    a == "" && b == "0000001   258\n" && (finish o t).toOption == some "0000003   768\n0000004\n"
  | _ => false

end Od

def runOd : Applet := TextApplet.run
    ("od [-b|-c|-d|-o|-x|-t TYPE] [-v] [-A n|o|d|x] [--endian=big|little] " ++
      "[-w[BYTES]] [-j BYTES] [-N BYTES] [FILE]...") fun args => do
  let opts ← IO.ofExcept (Od.parse args)
  if let some msg := opts.warning then reportError "od" msg
  let mut state : Od.State := {}
  for file in operandsOrStdin opts.files do
    if opts.stop == some state.pos then break
    let input ← if file == "-" then IO.getStdin
      else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .read
    repeat
      let n := Od.wanted opts.stop state.pos ByteChunkSize.sixtyFourKiB.value.toNat
      if n == 0 then break
      let chunk ← input.read n.toUSize
      if chunk.isEmpty then break
      let (next, text) := Od.step opts state chunk
      unless text.isEmpty do putStr text
      state := next
  putStr (← IO.ofExcept (Od.finish opts state))
  return exitOk

/-- Standalone entry point for `od`. -/
abbrev OdApplet := AppletTag "od" runOd

end Lutils
