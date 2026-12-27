-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_cpio_glob"] private opaque cpioMatch (pattern : @& String)
    (nulName : @& ByteArray) : IO Bool

private def cpioRead (input : IO.FS.Stream) (count : Nat) : IO ByteArray := do
  let mut bytes := ByteArray.empty
  while bytes.size < count do
    let chunk ← input.read (count - bytes.size).toUSize
    if chunk.isEmpty then throw (IO.userError "short read")
    bytes := bytes ++ chunk
  return bytes

private def cpioPad (count : Nat) : Nat := (4 - count % 4) % 4

private structure CpioEntry where
  name : ByteArray
  mode : Nat
  size : Nat
  headerSize : Nat

private def cpioHeader (input : IO.FS.Stream) : IO CpioEntry := do
  let header ← cpioRead input 110
  unless header.extract 0 6 == "070701".toUTF8 do throw (IO.userError "expected newc archive")
  -- Each header has thirteen eight-digit ASCII hexadecimal fields.
  let mut fields : Array Nat := #[]
  for i in [:13] do
    let mut value := 0
    for b in header.extract (6 + i * 8) (14 + i * 8) do
      let n := b.toNat
      if 48 ≤ n && n ≤ 57 then value := value * 16 + (n - 48)
      else if 65 ≤ n && n ≤ 70 then value := value * 16 + (n - 55)
      else if 97 ≤ n && n ≤ 102 then value := value * 16 + (n - 87)
      else throw (IO.userError "damaged cpio file")
    fields := fields.push value
  let length := fields[11]!
  if length < 2 || length >= 8192 then throw (IO.userError "invalid member name length")
  let raw ← cpioRead input length
  -- Archive member names are byte sequences, not necessarily UTF-8.
  let mut start := 0
  while start < length - 1 && raw[start]! == 47 do start := start + 1
  let name := raw.extract start (length - 1)
  if raw[length-1]! != 0 || name.toList.contains 0 then throw (IO.userError "invalid member name")
  let pad := cpioPad (110 + length)
  discard <| cpioRead input pad
  return ⟨name, fields[1]!, fields[6]!, 110 + length + pad⟩

def runCpio : Applet := TextApplet.run "cpio (-t | -i --to-stdout) [--quiet] [-F FILE] [PATTERN]..." fun args => do
  let opts ← TextApplet.parse args
    ["-t", "-i", "-it", "-ti", "--list", "--extract", "--to-stdout", "--quiet"] ["-F"]
  let listing := ["-t", "--list", "-it", "-ti"].any opts.has
  unless listing || ((opts.has "-i" || opts.has "--extract") && opts.has "--to-stdout") do
    throw (IO.userError "expected -t or -i --to-stdout")
  let source := opts.get "-F" "-"
  let input ← if source == "-" then IO.getStdin
    else IO.FS.Stream.ofHandle <$> IO.FS.Handle.mk source .read
  let stdout ← IO.getStdout
  let mut offset := 0
  repeat
    let entry ← cpioHeader input
    offset := offset + entry.headerSize
    if entry.name == "TRAILER!!!".toUTF8 then
      if entry.size != 0 then throw (IO.userError "invalid trailer")
      break
    let selected ← if opts.operands.isEmpty then pure true
      else
        let nulName := entry.name.push 0
        opts.operands.anyM (fun pat => cpioMatch pat nulName)
    if selected && listing then
      -- Render only the display name. Pattern matching and payloads stay byte-exact.
      let display := (decodeLossy entry.name).map fun c =>
        if c.toNat < 32 || c.toNat == 127 then '?' else c
      stdout.putStr (display ++ "\n")
    let emit := selected && !listing && (entry.mode &&& 0o170000) == 0o100000
    let mut left := entry.size
    while left > 0 do
      let bytes ← cpioRead input (min left 65536)
      if emit then stdout.write bytes
      left := left - bytes.size
    let pad := cpioPad entry.size
    discard <| cpioRead input pad
    offset := offset + entry.size + pad
  stdout.flush
  unless opts.has "--quiet" do IO.eprintln s!"{(offset + 511) / 512} blocks"
  return exitOk

/-- Standalone entry point for `cpio`. -/
abbrev CpioApplet := AppletTag "cpio" runCpio

end Lutils
