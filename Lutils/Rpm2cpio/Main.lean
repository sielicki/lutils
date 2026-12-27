-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Compression
import Lutils.Shared.Rpm
import Lutils.Shared.TextApplet

namespace Lutils

def runRpm2cpio : Applet := TextApplet.run "rpm2cpio [PACKAGE.rpm]" fun args => do
  if args.length > 1 then throw (IO.userError "too many operands")
  let name := args.headD "-"
  let data ← readOperandBytes name
  let header ← IO.ofExcept (Rpm.parse data name)
  let payload := data.extract header.stop data.size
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
