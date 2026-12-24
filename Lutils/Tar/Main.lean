import Lutils.Shared.Common

namespace Lutils

@[extern "lu_tar_extract"] private opaque writeTarFile (name : @& String)
    (contents : @& ByteArray) (mode : UInt32) : IO Unit

private def tarText (header : ByteArray) (start width : Nat) : IO String := do
  let bytes := (header.extract start (start + width)).toList.takeWhile (· != 0)
  let some value := String.fromUTF8? (ByteArray.mk bytes.toArray)
    | throw (IO.userError "invalid UTF-8 tar header")
  return value

private def tarOctal (raw : String) : IO Nat := do
  let mut n := 0
  let digits := raw.trimAscii.copy
  if digits.isEmpty then throw (IO.userError "empty numeric field")
  for c in digits.toList do
    if c < '0' || c > '7' then throw (IO.userError "invalid octal tar field")
    n := n * 8 + (c.toNat - 48)
  return n

private def checkTarHeader (header : ByteArray) : IO Unit := do
  let expected ← tarOctal (← tarText header 148 8)
  let mut sum := 0
  for h : i in [:header.size] do
    let byte := header[i]'h.2.1
    sum := sum + (if i >= 148 && i < 156 then 32 else byte.toNat)
  unless expected == sum do throw (IO.userError "invalid tar checksum")

private def tarMemberMatches (name operand : String) : Bool :=
  name == operand || name.startsWith (if operand.endsWith '/' then operand else operand ++ "/")

/-- Keep each listed member on one line and escape terminal controls. -/
private def tarDisplayName (name : String) : String := Id.run do
  let mut out := ""
  for c in name.toList do
    match c.toNat with
    | 7 => out := out ++ "\\a"
    | 8 => out := out ++ "\\b"
    | 9 => out := out ++ "\\t"
    | 10 => out := out ++ "\\n"
    | 11 => out := out ++ "\\v"
    | 12 => out := out ++ "\\f"
    | 13 => out := out ++ "\\r"
    | 92 => out := out ++ "\\\\"
    | n =>
      if n < 32 || (127 ≤ n && n < 160) then
        for byte in (String.singleton c).toUTF8.toList do
          let b := byte.toNat
          out := out ++ "\\" ++ toString (b / 64) ++ toString (b / 8 % 8) ++ toString (b % 8)
      else out := out.push c
  return out

private def extractTarFile (header : ByteArray) (name : String) (contents : ByteArray) : IO Unit := do
  -- Require a single component, a completely empty USTAR prefix, and only
  -- zero padding after the name. tarText stops at the first NUL.
  if name.isEmpty || name == "." || name == ".." || name.contains '/' || name.contains '\\' ||
      name.toList.any (fun c => c.toNat < 32 || (127 ≤ c.toNat && c.toNat < 160)) ||
      (header.extract 345 500).toList.any (· != 0) ||
      (header.extract name.utf8ByteSize 100).toList.any (· != 0) then
    throw (IO.userError "unsafe tar member name")
  let permissions ← tarOctal (← tarText header 100 8)
  try
    writeTarFile name contents permissions.toUInt32
  catch e =>
    throw (IO.userError s!"{name}: {describeError e}")

/-- List entries, stream regular files to stdout, or extract new regular
files with single-component names in the current directory. -/
def runTar : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "tar -tf|-xOf|-xf ARCHIVE [MEMBER]..." args then return code
  let mode :: archive :: names := args | do
    reportError prog "expected -tf, -xOf or -xf followed by an archive"
    return exitFail
  let listing := mode == "-tf" || mode == "tf"
  let extract := mode == "-xf" || mode == "xf"
  unless listing || extract || mode == "-xOf" || mode == "xOf" do
    reportError prog "expected -tf, -xOf or -xf"
    return exitFail
  try
    let data ← readOperandBytes archive
    let mut offset := 0
    let mut missing := names
    repeat
      if offset + 512 > data.size then throw (IO.userError "truncated tar header")
      let header := data.extract offset (offset + 512)
      if header.toList.all (· == 0) then break
      checkTarHeader header
      let length ← tarOctal (← tarText header 124 12)
      let leaf ← tarText header 0 100
      let parent ← tarText header 345 155
      let name := if parent.isEmpty then leaf else parent ++ "/" ++ leaf
      let kind := header[156]!
      unless [0, 48, 49, 50, 53].contains kind do
        throw (IO.userError "unsupported tar member type")
      offset := offset + 512
      if offset + length > data.size then throw (IO.userError "truncated tar member")
      if names.isEmpty || names.any (tarMemberMatches name) then
        missing := missing.filter (fun operand => !tarMemberMatches name operand)
        if listing then IO.println (tarDisplayName name)
        else if kind == 0 || kind == 48 then
          let contents := data.extract offset (offset + length)
          if extract then extractTarFile header name contents
          else writeStdout contents
        else if extract then throw (IO.userError "expected a regular tar member")
      offset := offset + ((length + 511) / 512) * 512
    if let first :: _ := missing then throw (IO.userError s!"{first}: not in archive")
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Multicall registration for `tar`. -/
abbrev TarApplet := AppletTag "tar" runTar

end Lutils
