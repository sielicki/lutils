-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Shared.BaseEncoding

namespace Lutils

@[extern "lu_install_new"] private opaque saveDecoded (src dest : @& String)
    (mode : UInt32) (timestampsFrom : @& String) : IO Unit

private def uuMode (raw : String) : IO UInt32 := do
  if raw.isEmpty then throw (IO.userError "missing mode")
  let mut mode := 0
  for c in raw.toList do
    unless '0' ≤ c && c ≤ '7' do throw (IO.userError "invalid mode")
    mode := mode * 8 + (c.toNat - 48)
    if mode > 0o7777 then throw (IO.userError "invalid mode")
  return (mode &&& 0o777).toUInt32

private def uuValue (c : Char) : IO Nat := do
  unless 32 ≤ c.toNat && c.toNat ≤ 96 do throw (IO.userError "invalid encoded character")
  return (c.toNat - 32) % 64

private def decodeUuLine (out : ByteArray) (line : String) : IO ByteArray := do
  let head :: rest := line.toList | throw (IO.userError "short file")
  let count ← uuValue head
  if count > 45 then throw (IO.userError "line too long")
  let mut bytes := out
  let mut left := count
  let mut chars := rest
  while left > 0 do
    let a :: b :: c :: d :: more := chars | throw (IO.userError "short file")
    let x ← uuValue a
    let y ← uuValue b
    let z ← uuValue c
    let w ← uuValue d
    bytes := bytes.push (x * 4 + y / 16).toUInt8
    if left ≥ 2 then bytes := bytes.push (y * 16 + z / 4).toUInt8
    if left ≥ 3 then bytes := bytes.push (z * 64 + w).toUInt8
    left := left - 3
    chars := more
  return bytes

private def decodeUuBody (lines : List String) (base64 : Bool) : IO ByteArray := do
  let mut bytes := ByteArray.empty
  for line in lines do
    if base64 then
      if line == "====" then
        -- The shared decoder accepts concatenated Base64 streams. A single
        -- begin-base64 block permits padding only after its final digit.
        let mut padded := false
        for byte in bytes do
          if byte == 61 then padded := true
          else if padded then throw (IO.userError "data after base64 padding")
        let result := BaseEncoding.decode .base64 false bytes
        unless result.valid do throw (IO.userError "invalid base64")
        return result.bytes
      bytes := bytes ++ line.toUTF8
    else
      if line == "end" then return bytes
      bytes ← decodeUuLine bytes line
  throw (IO.userError "short file")

def runUudecode : Applet := TextApplet.run "uudecode [-o OUTFILE] [INFILE]" fun args => do
  let opts ← TextApplet.parse args [] ["-o"]
  if opts.operands.length > 1 then throw (IO.userError "too many input files")
  let some text := String.fromUTF8? (← readOperandBytes (opts.operands.headD "-"))
    | throw (IO.userError "invalid encoded input")
  let lines := (text.replace "\r\n" "\n").splitOn "\n"
  let header :: body := lines.dropWhile (fun s =>
      !(s.startsWith "begin " || s.startsWith "begin-base64 "))
    | throw (IO.userError "no 'begin' line")
  let kind :: raw :: rest := header.splitOn " " | throw (IO.userError "invalid header")
  let mode ← uuMode raw
  let name := (" ".intercalate rest).trimAscii.copy
  let target := opts.get "-o" name
  if target.isEmpty then throw (IO.userError "missing output name")
  if target != "-" && target != "/dev/stdout" && opts.options.isEmpty then
    if name == "." || name == ".." || name.contains '/' || name.contains '\\' ||
        name.toList.any (fun c => c.toNat < 32 || c.toNat == 127) then
      throw (IO.userError "unsafe stored name")
  let data ← decodeUuBody body (kind == "begin-base64")
  if target == "-" || target == "/dev/stdout" then writeStdout data
  else
    -- Apply permissions via the descriptor. Never replace an existing output path.
    IO.FS.withTempDir fun dir => do
      let staged := dir / "decoded"
      IO.FS.writeBinFile staged data
      saveDecoded staged.toString target mode ""
  return exitOk

/-- Standalone entry point for `uudecode`. -/
abbrev UudecodeApplet := AppletTag "uudecode" runUudecode

end Lutils
