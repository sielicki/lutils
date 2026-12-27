-- SPDX-License-Identifier: Apache-2.0
import Lutils.Tar.Create
import Std.Data.HashMap

namespace Lutils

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

-- Keep the operation independent of the USTAR tag. The two directory
-- operations have different ownership and metadata rules.
private inductive TarOperation where
  | file | hardLink | symlink | directory | finishDirectory
  deriving BEq

@[extern "lu_tar_member"] private opaque tarMemberRaw (name target : @& String)
    (contents : @& ByteArray) (mode : UInt32) (mtime : UInt64) (kind : UInt8) : IO Bool

private def tarMember (name target : String) (contents : ByteArray)
    (mode : UInt32) (mtime : UInt64) (op : TarOperation) : IO Bool :=
  tarMemberRaw name target contents mode mtime (match op with
    | .file => 0
    | .hardLink => 1
    | .symlink => 2
    | .directory => 3
    | .finishDirectory => 4)

private def checkTarName (name : String) : IO Unit := do
  if name.isEmpty || name.startsWith "/" || name.contains '\\' ||
      name.toList.any (fun c => c.toNat < 32 || (127 ≤ c.toNat && c.toNat < 160)) then
    throw (IO.userError "unsafe tar member name")

private def tarPath (name : String) : IO String := do
  checkTarName name
  let parts := name.splitOn "/"
  if parts.contains ".." then throw (IO.userError "unsafe parent traversal")
  return "/".intercalate (parts.filter (fun part => part != "." && !part.isEmpty))

/-- Resolve only leading '..' segments against the link's parent, before any
potential symlink component. Only links to actual archive members are created. -/
private def tarLinkTarget (name target : String) : IO String := do
  checkTarName target
  let mut base := (name.splitOn "/").dropLast
  let mut rest := (target.splitOn "/").filter (fun part => part != "." && !part.isEmpty)
  while rest.head? == some ".." do
    if base.isEmpty then throw (IO.userError "link escapes archive directory")
    base := base.dropLast
    rest := rest.tail
  if rest.contains ".." then throw (IO.userError "unsafe link target")
  return "/".intercalate (base ++ rest)

private def checkedTarText (header : ByteArray) (start width : Nat) : IO String := do
  let name ← tarText header start width
  if (header.extract (start + name.utf8ByteSize) (start + width)).toList.any (· != 0) then
    throw (IO.userError "nonzero data after tar name")
  return name

private structure TarOverrides where
  name : Option String := none
  target : Option String := none

/-- PAX lengths count bytes, including the length prefix and newline. -/
private def tarPax (data : ByteArray) : IO TarOverrides := do
  let mut overrides : TarOverrides := {}
  let mut pos := 0
  while pos < data.size do
    let digits := ((data.extract pos (pos + 24)).toList.takeWhile (· != 32)).toArray
    let some size := (String.fromUTF8? (ByteArray.mk digits)).bind String.toNat?
      | throw (IO.userError "invalid PAX length")
    if size ≤ digits.size + 2 || pos + size > data.size || data[pos + size - 1]! != 10 then
      throw (IO.userError "truncated PAX entry")
    let some record := String.fromUTF8? (data.extract (pos + digits.size + 1) (pos + size - 1))
      | throw (IO.userError "invalid UTF-8 PAX entry")
    if record.startsWith "path=" then overrides := {overrides with name := some (record.drop 5).copy}
    if record.startsWith "linkpath=" then overrides := {overrides with target := some (record.drop 9).copy}
    if record.startsWith "GNU.sparse." || record.startsWith "size=" then
      throw (IO.userError "unsupported PAX layout")
    pos := pos + size
  return overrides

def readTar (opts : Tar.Options) (data : ByteArray) (exactFile := false) : IO Unit := do
  let listing := opts.action == 't'
  let extract := !listing && !opts.stdout
  let mut offset := 0
  let mut missing := opts.names
  let mut overrides : TarOverrides := {}
  let mut dirs : List (String × UInt32 × UInt64) := []
  let mut links : Array (String × String × TarOperation) := #[]
  let mut extracted : Std.HashMap String UInt8 := {}
  repeat
    if offset + 512 > data.size then throw (IO.userError "truncated tar header")
    let header := data.extract offset (offset + 512)
    if header.toList.all (· == 0) then break
    checkTarHeader header
    let length ← tarOctal (← tarText header 124 12)
    let tag := header[156]!
    offset := offset + 512
    let start := offset
    offset := offset + ((length + 511) / 512) * 512
    if offset > data.size then throw (IO.userError "truncated tar member")
    if tag == 120 || tag == 103 then
      let pax ← tarPax (data.extract start (start + length))
      if tag == 120 then overrides := pax
      continue
    if tag == 76 || tag == 75 then
      let value ← checkedTarText data start length
      if tag == 76 then overrides := {overrides with name := some value}
      else overrides := {overrides with target := some value}
      continue
    let leaf ← checkedTarText header 0 100
    let parent ← if (← tarText header 257 6) == "ustar" then checkedTarText header 345 155 else pure ""
    let name := overrides.name.getD (if parent.isEmpty then leaf else parent ++ "/" ++ leaf)
    let target := overrides.target
    overrides := {}
    unless [0, 48, 49, 50, 53].contains tag do
      throw (IO.userError "unsupported tar member type")
    -- Package metadata queries must never include a matching directory's children.
    let selected := fun (operand : String) => if exactFile then
        (tag == 0 || tag == 48) && (name == operand || name == "./" ++ operand)
      else tarMemberMatches name operand
    unless opts.names.isEmpty || opts.names.any selected do continue
    missing := missing.filter (fun operand => !selected operand)
    if listing then
      IO.println (tarDisplayName name)
      continue
    if !extract then
      if tag == 0 || tag == 48 then writeStdout (data.extract start (start + length))
      continue
    if opts.verbose then IO.println (tarDisplayName name)
    let path ← tarPath name
    if path.isEmpty then
      if tag == 53 then continue
      throw (IO.userError "empty member name")
    if tag == 49 || tag == 50 then
      let value := target.getD (← checkedTarText header 157 100)
      links := links.push (path, value, if tag == 49 then .hardLink else .symlink)
      continue
    let mode := (← tarOctal (← tarText header 100 8)).toUInt32
    let stamp := (← tarOctal (← tarText header 136 12)).toUInt64
    if tag == 53 then
      if ← tarMember path "" ByteArray.empty mode stamp .directory then
        dirs := (path, mode, stamp) :: dirs
    else
      discard <| tarMember path "" (data.extract start (start + length)) mode stamp .file
    extracted := extracted.insert path tag
  if let first :: _ := missing then throw (IO.userError s!"{first}: not in archive")
  -- No archive-provided symlink can redirect the extraction of a regular file.
  for (name, target, kind) in links do
    let resolved ← if kind == .hardLink then tarPath target else tarLinkTarget name target
    unless extracted.contains resolved do
      throw (IO.userError s!"{name}: link target was not extracted")
    let target := if kind == .hardLink then resolved else target
    discard <| tarMember name target ByteArray.empty 0 0 kind
  for (name, mode, stamp) in dirs do
    discard <| tarMember name "" ByteArray.empty mode stamp .finishDirectory

def runTar : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "tar -c|-x|-t [-f ARCHIVE] [MEMBER]..." args then return code
  try
    let opts ← Tar.parse args
    let cwd ← IO.Process.getCurrentDir
    let archive : System.FilePath := opts.archive
    let file := if archive.isAbsolute then archive else cwd / archive
    try
      if let some dir := opts.directory then IO.Process.setCurrentDir dir
      if opts.action == 'c' then
        let data ← Tar.create opts
        if opts.archive == "-" then writeStdout data else IO.FS.writeBinFile file data
      else
        let bytes ← if opts.archive == "-" then readStdinBytes else IO.FS.readBinFile file
        let codec := if opts.codec == .raw then Compression.detect bytes else opts.codec
        let data ← codec.apply bytes false
        readTar opts data
    finally
      if opts.directory.isSome then IO.Process.setCurrentDir cwd
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `tar`. -/
abbrev TarApplet := AppletTag "tar" runTar

end Lutils
