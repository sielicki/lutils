-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Compression
import Lutils.Shared.Rpm
import Lutils.Shared.TextApplet

namespace Lutils

private def cpioMagicBytes : Nat := 6
private def cpioSignatures : List String := ["070701", "070702", "070707", "07070X"]

private def Rpm.cpioPayload (data : ByteArray) (name : String) : Except String ByteArray := do
  let header ← Rpm.parse data name
  let payload := data.extract header.stop data.size
  let codec := Compression.detect payload
  if codec == .raw then throw "unsupported RPM payload compression"
  let archive ← codec.decode payload
  -- Do not pass an undecoded stream or an unrelated payload to cpio.
  let magic := archive.extract 0 cpioMagicBytes
  unless cpioSignatures.any (fun tag => tag.toUTF8 == magic) do
    throw "expected a cpio payload"
  return archive

#guard Rpm.cpioPayload ByteArray.empty "-" = .error "invalid RPM lead"

def runRpm2cpio : Applet := TextApplet.run "rpm2cpio [PACKAGE.rpm]" fun args => do
  if args.length > 1 then throw (IO.userError "too many operands")
  let name := args.headD "-"
  let data ← readOperandBytes name
  writeStdout (← IO.ofExcept (Rpm.cpioPayload data name))
  return exitOk

/-- Standalone entry point for `rpm2cpio`. -/
abbrev Rpm2cpioApplet := AppletTag "rpm2cpio" runRpm2cpio

end Lutils
