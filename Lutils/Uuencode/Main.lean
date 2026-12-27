-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet
import Lutils.Shared.BaseEncoding

namespace Lutils

@[extern "lu_permission_bits"] private opaque sourceMode (path : @& String) : IO UInt32
@[extern "lu_current_umask"] private opaque currentMask : IO UInt32

private def uuDigit (value : Nat) : UInt8 :=
  let digit := value % 64
  if digit == 0 then 96 else (digit + 32).toUInt8

private def uuLine (data : ByteArray) : ByteArray := Id.run do
  let mut line := ByteArray.empty.push (uuDigit data.size)
  for i in [0:data.size:3] do
    let a := ((data[i]?).getD 0).toNat
    let b := ((data[i+1]?).getD 0).toNat
    let c := ((data[i+2]?).getD 0).toNat
    line := line.push (uuDigit (a / 4))
    line := line.push (uuDigit (a * 16 + b / 16))
    line := line.push (uuDigit (b * 4 + c / 64))
    line := line.push (uuDigit c)
  return line

def runUuencode : Applet := TextApplet.run "uuencode [-m] [FILE] STORED_NAME" fun args => do
  let opts ← TextApplet.parse args ["-m"] []
  let (file, name) ← match opts.operands with
    | [name] => pure ("-", name)
    | [file, name] => pure (file, name)
    | _ => throw (IO.userError "expected [FILE] STORED_NAME")
  if name.isEmpty || name.contains '\n' || name.contains '\r' then
    throw (IO.userError "invalid stored name")
  let mode ← if file == "-" then do
      let mask ← currentMask
      pure (0o666 &&& (~~~mask))
    else do
      pure ((← sourceMode file) &&& 0o777)
  let input ← if file == "-" then IO.getStdin
    else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk file .read
  let base64 := opts.has "-m"
  let marker := if base64 then "begin-base64" else "begin"
  let permissions := String.ofList (Nat.toDigits 8 mode.toNat)
  let stdout ← IO.getStdout
  stdout.putStr s!"{marker} {permissions} {name}\n"
  repeat
    let mut row := ByteArray.empty
    while row.size < 45 do
      let chunk ← input.read (45 - row.size).toUSize
      if chunk.isEmpty then break
      row := row ++ chunk
    if row.isEmpty then break
    let encoded := if base64 then BaseEncoding.encode .base64 row else uuLine row
    stdout.write (encoded.push 10)
    if row.size < 45 then break
  stdout.putStr (if base64 then "====\n" else "`\nend\n")
  stdout.flush
  return exitOk

/-- Standalone entry point for `uuencode`. -/
abbrev UuencodeApplet := AppletTag "uuencode" runUuencode

end Lutils
