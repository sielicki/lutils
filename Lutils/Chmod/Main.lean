/- chmod utility. -/
import Lutils.Shared.Posix

namespace Lutils

open Posix

def runChmod : Applet := command "chmod MODE FILE..." fun args => do
  let (mode, paths) ← match args with
    | [] | ["--"] => invalid "missing mode"
    -- Pass the separator on to forPaths so every path remains literal.
    | "--" :: mode :: paths => pure (mode, "--" :: paths)
    | mode :: paths => pure (mode, paths)
  let mut bits := 0
  if mode.isEmpty then invalid "expected an octal mode"
  for digit in mode.toList do
    if digit < '0' || digit > '7' then invalid "expected an octal mode"
    bits := bits * 8 + (digit.toNat - '0'.toNat)
    if bits > 4095 then invalid "mode out of range"
  forPaths paths fun path => setMode path bits.toUInt32

/-- Multicall registration for `chmod`. -/
abbrev ChmodApplet := AppletTag "chmod" runChmod

end Lutils
