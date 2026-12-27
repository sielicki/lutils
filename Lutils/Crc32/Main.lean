-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.LegacySum
import Lutils.Shared.TextApplet

namespace Lutils

private def crc32File (file : String) : IO String := do
  let readChunk ← operandChunkReader file .fourMiB
  let mut crc : UInt32 := 0xffffffff
  repeat
    let bytes ← readChunk
    if bytes.isEmpty then break
    for byte in bytes do
      crc := LegacySum.crc32bStep crc byte
  return padLeft 8 '0' (String.ofList (Nat.toDigits 16 (~~~crc).toNat)).toLower

def runCrc32 : Applet := fun prog args =>
  TextApplet.run "crc32 [FILE]..." (fun args => do
    let files := (← TextApplet.parse args [] []).operands
    let mut status := exitOk
    for file in operandsOrStdin files do
      try
        let result ← crc32File file
        IO.println (if files.isEmpty then result else result ++ " " ++ file)
      catch e =>
        if isBrokenPipe e then return exitOk
        reportFileError prog file e
        status := exitFail
    return status) prog args

/-- Standalone entry point for `crc32`. -/
abbrev Crc32Applet := AppletTag "crc32" runCrc32

end Lutils
