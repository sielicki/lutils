-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.Md5

namespace Lutils

private def uuidByteCount : USize := 16
private def md5VersionDigit : Char := '3'
private def randomVersionDigit : Char := '4'

-- Offsets count hex digits before hyphens are inserted (8-4-4-4-12).
private def versionOffset : Nat := 12
private def variantOffset : Nat := 16
private def hyphenOffsets : List Nat := [8, versionOffset, variantOffset, 20]

-- The UUID variant fixes the high two bits to 10 and preserves the low two.
private def variantDigits : Array Char := #['8', '9', 'a', 'b']

private def uuidText (hex : String) (version : Char) : String := Id.run do
  let mut out := ""
  let mut i := 0
  for c in hex.toList do
    if hyphenOffsets.contains i then out := out.push '-'
    if i == versionOffset then out := out.push version
    else if i == variantOffset then
      let bits := if c.isDigit then c.toNat - '0'.toNat else c.toNat - 'a'.toNat + 10
      out := out.push (variantDigits[bits % variantDigits.size]!)
    else out := out.push c
    i := i + 1
  return out

private def uuidNamespace? (key : String) : Option ByteArray :=
  -- The standard namespace UUIDs differ only in their fourth byte.
  let bytes (tag : UInt8) := ByteArray.mk #[0x6b, 0xa7, 0xb8, tag, 0x9d, 0xad, 0x11, 0xd1,
      0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8]
  match key with
  | "@dns" => some (bytes 0x10)
  | "@url" => some (bytes 0x11)
  | "@oid" => some (bytes 0x12)
  | "@x500" | "@x.500" => some (bytes 0x14)
  | _ => none

/-- `uuidgen [-r]` generates a random v4 UUID. `uuidgen -n NS -N NAME -m` generates
a v3 UUID for `@dns`, `@url`, `@oid`, `@x500` or `@x.500`. Long forms are also accepted. -/
def runUuidgen : Applet := fun prog args => do
  let usage := "uuidgen [-r | -n NS -N NAME -m]\n  NS is @dns, @url, @oid, @x500 or @x.500"
  if let some code ← handleMetaFlags prog usage args then return code
  try
    match args with
    | [] | ["-r"] | ["--random"] =>
        IO.println (uuidText (hexEncode (← IO.getRandomBytes uuidByteCount)) randomVersionDigit)
    | ["--namespace", key, "--name", name, "--md5"] | ["-n", key, "-N", name, "-m"] =>
        let some ns := uuidNamespace? key | do
          reportError prog s!"unknown namespace alias: '{key}'"
          return exitFail
        IO.println (uuidText (Md5.digest (ns ++ name.toUTF8)) md5VersionDigit)
    | _ =>
        reportError prog "expected -r or -n NS -N NAME -m"
        return exitFail
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `uuidgen`. -/
abbrev UuidgenApplet := AppletTag "uuidgen" runUuidgen

end Lutils
