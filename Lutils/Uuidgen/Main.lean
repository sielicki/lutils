import Lutils.Shared.Common
import Lutils.Shared.Md5

namespace Lutils


private def uuidText (hex : String) (version : Char) : String := Id.run do
  let mut out := ""
  let mut i := 0
  for c in hex.toList do
    if [8, 12, 16, 20].contains i then out := out.push '-'
    if i == 12 then out := out.push version
    else if i == 16 then
      let bits := if c.isDigit then c.toNat - '0'.toNat else c.toNat - 'a'.toNat + 10
      out := out.push (#['8', '9', 'a', 'b'][bits % 4]!)
    else out := out.push c
    i := i + 1
  return out

/-- Generate random version 4 UUIDs or DNS namespace version 3 UUIDs. -/
def runUuidgen : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "uuidgen [-r | -n @dns -N NAME -m]" args then return code
  try
    match args with
    | [] | ["-r"] | ["--random"] =>
        IO.println (uuidText (hexEncode (← IO.getRandomBytes 16)) '4')
    | ["--namespace", "@dns", "--name", name, "--md5"] | ["-n", "@dns", "-N", name, "-m"] =>
        let dns := ByteArray.mk #[0x6b, 0xa7, 0xb8, 0x10, 0x9d, 0xad, 0x11, 0xd1,
            0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8]
        IO.println (uuidText (Md5.digest (dns ++ name.toUTF8)) '3')
    | _ =>
        reportError prog "expected -r or -n @dns -N NAME -m"
        return exitFail
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `uuidgen`. -/
abbrev UuidgenApplet := AppletTag "uuidgen" runUuidgen

end Lutils
