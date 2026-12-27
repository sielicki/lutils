-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.LegacySum
import Lutils.Shared.TextApplet

namespace Lutils

private def crc32Line (checksum : UInt32) (file : Option String) : String :=
  let hex := padLeft 8 '0' (String.ofList (Nat.toDigits 16 checksum.toNat)).toLower
  match file with
  | none => hex
  | some name => hex ++ " " ++ name

#guard crc32Line 0 none == "00000000"
#guard crc32Line 0xabc (some "-") == "00000abc -"

private def crc32File (file : String) : IO UInt32 := do
  let readChunk ← operandChunkReader file .fourMiB
  let mut crc : UInt32 := 0xffffffff
  repeat
    let bytes ← readChunk
    if bytes.isEmpty then break
    crc := LegacySum.crc32bUpdate crc bytes
  return ~~~crc

def runCrc32 : Applet := fun prog args =>
  TextApplet.run "crc32 [FILE]..." (fun args => do
    let files := (← TextApplet.parse args [] []).operands
    let mut status := exitOk
    for file in operandsOrStdin files do
      try
        let result ← crc32File file
        IO.println (crc32Line result (if files.isEmpty then none else some file))
      catch e =>
        if isBrokenPipe e then return exitOk
        reportFileError prog file e
        status := exitFail
    return status) prog args

/-- Standalone entry point for `crc32`. -/
abbrev Crc32Applet := AppletTag "crc32" runCrc32

end Lutils
