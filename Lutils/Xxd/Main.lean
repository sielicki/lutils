-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Shared.BaseEncoding
import Lutils.Shared.Cli
import Lutils.Shared.ProofGuard

namespace Lutils

namespace Xxd

private def formatAddress (address : Nat) : String :=
  padLeft 8 '0' (String.ofList (Nat.toDigits 16 address)).toLower

private def hexByte (byte : Nat) : String :=
  padLeft 2 '0' (String.ofList (Nat.toDigits 16 byte)).toLower

private def formatRow (data : ByteArray) (address columns group : Nat) : String := Id.run do
  let mut hex := ""
  let mut printable := ""
  for i in [:columns] do
    if i != 0 && group != 0 && i % group == 0 then hex := hex.push ' '
    if h : i < data.size then
      let byte := data[i].toNat
      hex := hex ++ hexByte byte
      printable := printable.push (if 32 ≤ byte && byte < 127 then Char.ofNat byte else '.')
    else
      hex := hex ++ "  "
  return formatAddress address ++ ": " ++ hex ++ "  " ++ printable

private def nameChar (byte : UInt8) : Char :=
  let c := Char.ofNat byte.toNat
  if c.isAlphanum then c else '_'

/-- BusyBox sanitizes the entire operand one byte at a time, including path separators. -/
def includeName (file : String) : String :=
  let chars := file.toUTF8.toList.map nameChar
  String.ofList (if chars.head?.any Char.isDigit then '_' :: '_' :: chars else chars)

theorem includeName_chars (file : String) :
    (includeName file).toList.head?.any Char.isDigit = false ∧
      ∀ c ∈ (includeName file).toList, c.isAlphanum = true ∨ c = '_' := by
  have valid : ∀ c ∈ file.toUTF8.toList.map nameChar, c.isAlphanum = true ∨ c = '_' := by
    intro c hc
    obtain ⟨byte, _, rfl⟩ := List.mem_map.mp hc
    simp only [nameChar]
    split
    · exact .inl (by assumption)
    · exact .inr rfl
  simp only [includeName, String.toList_ofList]
  split
  · rw [List.forall_mem_cons, List.forall_mem_cons]
    exact ⟨rfl, .inr rfl, .inr rfl, valid⟩
  next h => exact ⟨by simpa using h, valid⟩

#guard_proofs includeName_chars

private def includeRow (data : ByteArray) (columns : Nat) (first : Bool) : String := Id.run do
  -- BusyBox uses an ungrouped hex byte at width one.
  if columns == 1 then return " " ++ hexEncode data
  let mut out := if first then " " else ""
  for byte in data do
    out := out ++ " 0x" ++ hexByte byte.toNat ++ ","
  return out

#guard includeName "9-dir/café.bin" == "__9_dir_caf___bin"
#guard includeName "-" == "_"
#guard includeRow (ByteArray.mk #[0, 255]) 12 true == "  0x00, 0xff,"
#guard includeRow "a".toUTF8 1 true == " 61"

/-- Append the hex field of a contiguous row, ignoring the printable column. -/
def addRow (hex line : String) : Except String String := do
  if line.isEmpty then return hex
  let address :: body := line.splitOn ":" | throw "expected an address"
  if body.isEmpty || address.toLower != formatAddress (hex.length / 2) then
    throw "expected contiguous addresses"
  let field := (((":".intercalate body).trimAscii.copy).splitOn "  ").headD ""
  return hex ++ field.replace " " ""

/-- A row error after any accepted prefix survives every possible suffix. -/
theorem first_row_error (before after : List String) (hex bad msg : String)
    (accepted : before.foldlM addRow "" = .ok hex) (rejected : addRow hex bad = .error msg) :
    (before ++ bad :: after).foldlM addRow "" = .error msg := by
  rw [List.foldlM_append, accepted]
  change (bad :: after).foldlM addRow hex = _
  simp only [List.foldlM_cons, rejected, Bind.bind, Except.bind]

#guard_proofs first_row_error

def decode (input : ByteArray) (plain : Bool) : Except String ByteArray := do
  let some text := String.fromUTF8? input | throw "invalid hex input"
  let lines := text.splitOn "\n"
  let hex ← if plain then pure (String.join lines) else lines.foldlM addRow ""
  let bytes := BaseEncoding.decode .base16 false ("".intercalate (wordsOf hex)).toUTF8
  unless bytes.valid do throw "invalid hex input"
  return bytes.bytes

#guard (decode "00f\nF 41\n".toUTF8 true).toOption == some (ByteArray.mk #[0, 255, 65])
#guard (decode (formatRow "ab".toUTF8 0 4 1).toUTF8 false).toOption == some "ab".toUTF8
#guard (decode "00000000: 61 3a  a:\n\n00000002: 62  b\n".toUTF8 false).toOption ==
  some "a:b".toUTF8
#guard match decode "00000000: zz\n00000002: 41\n".toUTF8 false with
  | .error msg => msg == "expected contiguous addresses"
  | .ok _ => false
#guard (decode "41a".toUTF8 true).toOption.isNone
#guard (decode (ByteArray.mk #[255]) false).toOption.isNone

-- Split include clusters like -ic4 up to the first option that takes a value.
private def shortOptions (arg : String) : List String :=
  if !arg.startsWith "-" then [arg]
  else
    let (flags, rest) := arg.toList.tail.span ("ipr".contains ·)
    if !flags.contains 'i' then [arg]
    else
      flags.map (fun c => "-" ++ String.singleton c) ++
        if rest.isEmpty then [] else ["-" ++ String.ofList rest]

open scoped TextApplet in
private def parse (args : List String) : Except String TextApplet.Args := do
  let (before, after) := args.span (· != "--")
  let opts ← cli% (before.flatMap shortOptions ++ after)
    ["-i", "-p", "-ps", "-r", "-g" : required, "-c" : required, "-l" : required,
      "-s" : required, "-o" : required]
  if opts.operands.length > 1 then throw "too many input files"
  return opts

private structure Dump where
  plain : Bool
  cStyle : Bool
  columns : Nat
  group : Nat
  skip : Nat
  limit : Option Nat
  offset : Nat

private def dumpOptions (opts : TextApplet.Args) (plain : Bool) : Except String Dump := do
  let cStyle := opts.has "-i"
  let width ← TextApplet.parseNatural (opts.get "-c" "0")
  let columns := if width != 0 then width else if plain then 30 else if cStyle then 12 else 16
  if columns > (if cStyle then 2147483647 else 4096) then throw "row width out of range"
  let group ← TextApplet.parseNatural (opts.get "-g" "2")
  let skip ← TextApplet.parseNatural (opts.get "-s" "0")
  let limit ← if opts.options.any (fun p => p.1 == "-l") then
      some <$> TextApplet.parseNatural (opts.get "-l" "")
    else pure none
  -- Include rows have no displayed address, but a signed -o is legal.
  let raw := opts.get "-o" "0"
  let offset ← TextApplet.parseNatural (if cStyle && raw.startsWith "-" then (raw.drop 1).copy else raw)
  return ⟨plain, cStyle, columns, group, skip, limit, offset⟩

private def dump (file : String) (opts : Dump) : IO Nat := do
  if opts.cStyle && opts.limit == some 0 then return 0
  let input ← if file == "-" then IO.getStdin
    else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .read
  let mut remaining := opts.skip
  while remaining > 0 do
    let chunk ← input.read (min remaining 65536).toUSize
    if chunk.isEmpty then return opts.skip - remaining
    remaining := remaining - chunk.size
  -- Stop at the requested length even if stdin stays open or has no EOF.
  let mut count := 0
  while opts.limit != some count do
    -- Very wide include lines can span several bounded reads.
    let column := count % opts.columns
    let size := min 4096 (opts.columns - column)
    let wanted := min size (opts.limit.getD (count + size) - count)
    let mut row := ByteArray.empty
    while row.size < wanted do
      let chunk ← input.read (wanted - row.size).toUSize
      if chunk.isEmpty then break
      row := row ++ chunk
    if row.isEmpty then break
    let text := if opts.plain then hexEncode row
      else if opts.cStyle then includeRow row opts.columns (column == 0)
      else formatRow row (opts.offset + opts.skip + count) opts.columns opts.group
    count := count + row.size
    if count % opts.columns == 0 then IO.println text else IO.print text
    if row.size < wanted then break
  if count % opts.columns != 0 then IO.println ""
  -- The include length records the final input address, including any skipped prefix.
  return opts.skip + count

end Xxd

def runXxd : Applet := TextApplet.run "xxd [-i] [-p] [-r] [-g N] [-c N] [-l N] [-s N] [-o N] [FILE]" fun args => do
  let opts ← IO.ofExcept (Xxd.parse args)
  let plain := opts.has "-p" || opts.has "-ps"
  let file := opts.operands.headD "-"
  if opts.has "-r" then
    if !opts.options.isEmpty then throw (IO.userError "unsupported reverse options")
    writeStdout (← IO.ofExcept (Xxd.decode (← readOperandBytes file) plain))
    return exitOk
  let config ← IO.ofExcept (Xxd.dumpOptions opts plain)
  let name := if config.cStyle then opts.operands.head?.map Xxd.includeName else none
  if let some id := name then IO.println ("unsigned char " ++ id ++ "[] = {")
  let length ← Xxd.dump file config
  if let some id := name then
    IO.println ("};\nunsigned int " ++ id ++ "_len = " ++ toString length ++ ";")
  return exitOk

/-- Standalone entry point for `xxd`. -/
abbrev XxdApplet := AppletTag "xxd" runXxd

end Lutils
