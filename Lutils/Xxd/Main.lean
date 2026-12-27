-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Shared.BaseEncoding
import Lutils.Shared.ProofGuard

namespace Lutils

namespace Xxd

private def formatAddress (address : Nat) : String :=
  padLeft 8 '0' (String.ofList (Nat.toDigits 16 address)).toLower

private def formatRow (data : ByteArray) (address columns group : Nat) : String := Id.run do
  let mut hex := ""
  let mut printable := ""
  for i in [:columns] do
    if i != 0 && group != 0 && i % group == 0 then hex := hex.push ' '
    if h : i < data.size then
      let byte := data[i].toNat
      hex := hex ++ padLeft 2 '0' (String.ofList (Nat.toDigits 16 byte)).toLower
      printable := printable.push (if 32 ≤ byte && byte < 127 then Char.ofNat byte else '.')
    else
      hex := hex ++ "  "
  return formatAddress address ++ ": " ++ hex ++ "  " ++ printable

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

end Xxd

def runXxd : Applet := TextApplet.run "xxd [-p] [-r] [-g N] [-c N] [-l N] [-s N] [-o N] [FILE]" fun args => do
  let opts ← TextApplet.parse args ["-p", "-ps", "-r"] ["-g", "-c", "-l", "-s", "-o"]
  if opts.operands.length > 1 then throw (IO.userError "too many input files")
  let plain := opts.has "-p" || opts.has "-ps"
  let file := opts.operands.headD "-"
  if opts.has "-r" then
    if !opts.options.isEmpty then throw (IO.userError "unsupported reverse options")
    writeStdout (← IO.ofExcept (Xxd.decode (← readOperandBytes file) plain))
    return exitOk
  let width ← TextApplet.natural (opts.get "-c" "0")
  let columns := if width != 0 then width else if plain then 30 else 16
  if columns > 4096 then throw (IO.userError "row width out of range")
  let group ← TextApplet.natural (opts.get "-g" "2")
  let skip ← TextApplet.natural (opts.get "-s" "0")
  let limit ← if opts.options.any (fun p => p.1 == "-l") then
      some <$> TextApplet.natural (opts.get "-l" "")
    else pure none
  let offset ← TextApplet.natural (opts.get "-o" "0")
  let input ← if file == "-" then IO.getStdin
    else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .read
  let mut remaining := skip
  while remaining > 0 do
    let chunk ← input.read (min remaining 65536).toUSize
    if chunk.isEmpty then return exitOk
    remaining := remaining - chunk.size
  -- Stop at the requested length even if stdin stays open or has no EOF.
  let mut count := 0
  while limit != some count do
    let wanted := min columns (limit.getD (count + columns) - count)
    let mut row := ByteArray.empty
    while row.size < wanted do
      let chunk ← input.read (wanted - row.size).toUSize
      if chunk.isEmpty then break
      row := row ++ chunk
    if row.isEmpty then break
    IO.println (if plain then hexEncode row else Xxd.formatRow row (offset + skip + count) columns group)
    count := count + row.size
    if row.size < wanted then break
  return exitOk

/-- Standalone entry point for `xxd`. -/
abbrev XxdApplet := AppletTag "xxd" runXxd

end Lutils
