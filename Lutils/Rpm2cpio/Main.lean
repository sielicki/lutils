-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Compression
import Lutils.Shared.TextApplet

namespace Lutils

/-- Skip a header, its 16-byte index entries, and its byte store. No tags are
needed to identify the compressed payload. Size calculations use Nat. -/
private def rpmHeaderEnd (data : ByteArray) (offset : Nat) (name : String) : IO Nat := do
  if offset + 16 > data.size then throw (IO.userError "truncated RPM header")
  let word := fun pos => (data.extract (offset + pos) (offset + pos + 4)).toList.foldl
    (fun n b => n * 256 + b.toNat) 0
  if word 0 != 0x8eade801 then throw (IO.userError s!"invalid RPM header magic in '{name}'")
  let stop := offset + 16 + (word 8) * 16 + word 12
  if stop > data.size then throw (IO.userError "truncated RPM index or store")
  return stop

def runRpm2cpio : Applet := TextApplet.run "rpm2cpio [PACKAGE.rpm]" fun args => do
  if args.length > 1 then throw (IO.userError "too many operands")
  let name := args.headD "-"
  let data ← readOperandBytes name
  if data.size < 96 || (data.extract 0 4).toList != [0xed, 0xab, 0xee, 0xdb] then
    throw (IO.userError "invalid RPM lead")
  let sigEnd ← rpmHeaderEnd data 96 name
  -- Only the signature store is padded to an eight-byte boundary.
  let payloadStart ← rpmHeaderEnd data ((sigEnd + 7) / 8 * 8) name
  let payload := data.extract payloadStart data.size
  let codec := Compression.detect payload
  if codec == .raw then throw (IO.userError "unsupported RPM payload compression")
  let archive ← codec.apply payload false
  -- Do not pass an undecoded stream or an unrelated payload to cpio.
  let magic := archive.extract 0 6
  unless ["070701", "070702", "070707", "07070X"].any (fun tag => tag.toUTF8 == magic) do
    throw (IO.userError "expected a cpio payload")
  writeStdout archive
  return exitOk

/-- Standalone entry point for `rpm2cpio`. -/
abbrev Rpm2cpioApplet := AppletTag "rpm2cpio" runRpm2cpio

end Lutils
