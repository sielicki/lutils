-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Shared.BaseEncoding

namespace Lutils

private def xxdRow (data : ByteArray) (address columns group : Nat) : String := Id.run do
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
  let pos := padLeft 8 '0' (String.ofList (Nat.toDigits 16 address)).toLower
  return pos ++ ": " ++ hex ++ "  " ++ printable

private def reverseXxd (input : ByteArray) (plain : Bool) : IO ByteArray := do
  let some text := String.fromUTF8? input | throw (IO.userError "invalid hex input")
  let mut hex := ""
  for line in text.splitOn "\n" do
    if line.isEmpty then continue
    if plain then
      hex := hex ++ line
    else
      let address :: body := line.splitOn ":" | throw (IO.userError "expected an address")
      let expected := padLeft 8 '0' (String.ofList (Nat.toDigits 16 (hex.length / 2))).toLower
      if body.isEmpty || address.toLower != expected then
        throw (IO.userError "expected contiguous addresses")
      let field := (((":".intercalate body).trimAscii.copy).splitOn "  ").headD ""
      hex := hex ++ field.replace " " ""
  let bytes := BaseEncoding.decode .base16 false ("".intercalate (wordsOf hex)).toUTF8
  unless bytes.valid do throw (IO.userError "invalid hex input")
  return bytes.bytes

def runXxd : Applet := TextApplet.run "xxd [-p] [-r] [-g N] [-c N] [-l N] [-s N] [-o N] [FILE]" fun args => do
  let opts ← TextApplet.parse args ["-p", "-ps", "-r"] ["-g", "-c", "-l", "-s", "-o"]
  if opts.operands.length > 1 then throw (IO.userError "too many input files")
  let plain := opts.has "-p" || opts.has "-ps"
  let file := opts.operands.headD "-"
  if opts.has "-r" then
    if !opts.options.isEmpty then throw (IO.userError "unsupported reverse options")
    writeStdout (← reverseXxd (← readOperandBytes file) plain)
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
    IO.println (if plain then hexEncode row else xxdRow row (offset + skip + count) columns group)
    count := count + row.size
    if row.size < wanted then break
  return exitOk

/-- Standalone entry point for `xxd`. -/
abbrev XxdApplet := AppletTag "xxd" runXxd

end Lutils
