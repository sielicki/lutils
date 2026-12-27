-- SPDX-License-Identifier: Apache-2.0
import Lutils.Tar.Create
import Lutils.Tar.Path
import Std.Data.HashMap

namespace Lutils

private def tarText (header : ByteArray) (start width : Nat) : Except String String := do
  let bytes := (header.extract start (start + width)).toList.takeWhile (· != 0)
  let some value := String.fromUTF8? (ByteArray.mk bytes.toArray)
    | throw "invalid UTF-8 tar header"
  return value

private def tarOctal (raw : String) : Except String Nat := do
  let mut n := 0
  let digits := raw.trimAscii.copy
  if digits.isEmpty then throw "empty numeric field"
  for c in digits.toList do
    if c < '0' || c > '7' then throw "invalid octal tar field"
    n := n * 8 + (c.toNat - 48)
  return n

private def checkTarHeader (header : ByteArray) : Except String Unit := do
  let expected ← tarOctal (← tarText header 148 8)
  let mut sum := 0
  for h : i in [:header.size] do
    let byte := header[i]'h.2.1
    sum := sum + (if i >= 148 && i < 156 then 32 else byte.toNat)
  unless expected == sum do throw "invalid tar checksum"

/-- Read lists relative to the invocation directory, before applying -C. -/
private def tarSelection (opts : Tar.Options) : IO Tar.Selection := do
  let mut result : Tar.Selection := {}
  let mut stdinUsed := opts.archive == "-"
  let mut hasNameList := false
  for (mode, input) in opts.inputs do
    match input with
    | .name value => result := result.add mode value false
    | .pattern value => result := result.add mode value true
    | .fromFile path excluded =>
      if !excluded then hasNameList := true
      if path == "-" then
        if stdinUsed then throw (IO.userError "multiple uses of standard input")
        stdinUsed := true
      result ← IO.ofExcept (result.addFile mode (← readOperandBytes path) excluded)
  if hasNameList && result.members.isEmpty && opts.action == 'x' then
    throw (IO.userError "refusing unrestricted extraction with an empty member list")
  return {result with members := result.members.reverse}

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
  | file
  | hardLink (source : Tar.MemberPath)
  | symlink (target : Tar.NameText)
  | directory
  | finishDirectory

@[extern "lu_tar_member"] private opaque tarMemberRaw (name source : @& Array String)
    (target : @& String) (contents : @& ByteArray) (mode : UInt32) (mtime : UInt64)
    (kind : UInt8) : IO Bool

private def tarMember (name : Tar.MemberPath) (contents : ByteArray)
    (mode : UInt32) (mtime : UInt64) (op : TarOperation) : IO Bool :=
  let (kind, source, target) : UInt8 × Array String × String := match op with
    | .file => (0, #[], "")
    | .hardLink path => (1, path.parts.toArray, "")
    | .symlink link => (2, #[], link.text)
    | .directory => (3, #[], "")
    | .finishDirectory => (4, #[], "")
  tarMemberRaw name.parts.toArray source target contents mode mtime kind

private def checkedTarText (header : ByteArray) (start width : Nat) : Except String String := do
  let name ← tarText header start width
  if (header.extract (start + name.utf8ByteSize) (start + width)).toList.any (· != 0) then
    throw "nonzero data after tar name"
  return name

private structure TarOverrides where
  name : Option String := none
  target : Option String := none

/-- PAX lengths count bytes, including the length prefix and newline. -/
private def tarPax (data : ByteArray) : Except String TarOverrides := do
  let mut overrides : TarOverrides := {}
  let mut pos := 0
  while pos < data.size do
    let digits := ((data.extract pos (pos + 24)).toList.takeWhile (· != 32)).toArray
    let some size := (String.fromUTF8? (ByteArray.mk digits)).bind String.toNat?
      | throw "invalid PAX length"
    if size ≤ digits.size + 2 || pos + size > data.size || data[pos + size - 1]? != some 10 then
      throw "truncated PAX entry"
    let some record := String.fromUTF8? (data.extract (pos + digits.size + 1) (pos + size - 1))
      | throw "invalid UTF-8 PAX entry"
    if record.startsWith "path=" then overrides := {overrides with name := some (record.drop 5).copy}
    if record.startsWith "linkpath=" then overrides := {overrides with target := some (record.drop 9).copy}
    if record.startsWith "GNU.sparse." || record.startsWith "size=" then
      throw "unsupported PAX layout"
    pos := pos + size
  return overrides

/-- Skip the header and round the payload up to whole blocks. -/
private def nextTarOffset (offset length : Nat) : Nat :=
  offset + 512 + ((length + 511) / 512) * 512

/-- Padding never hides payload bytes or consumes an extra block. -/
private theorem nextTarOffset_bounds (offset length : Nat) :
    offset + 512 + length ≤ nextTarOffset offset length ∧
    nextTarOffset offset length < offset + 512 + length + 512 ∧
    nextTarOffset offset length % 512 = offset % 512 := by
  unfold nextTarOffset
  omega

private structure TarEntry where
  header : ByteArray
  name : String
  target : Option String
  tag : UInt8
  start : Nat
  length : Nat
  next : Nat

/-- Consume extension records until one ordinary member or a zero block.
Store the payload range so listing never needs to copy a member's contents. -/
private def nextTarEntry (data : ByteArray) (offset : Nat) (overrides : TarOverrides) :
    Except String (Option TarEntry) :=
  if h : offset + 512 ≤ data.size then do
    let start := offset + 512
    let header := data.extract offset start
    if header.toList.all (· == 0) then return none
    checkTarHeader header
    let length ← tarOctal (← tarText header 124 12)
    let tag := data[offset + 156]'(by omega)
    let next := nextTarOffset offset length
    if next > data.size then throw "truncated tar member"
    if tag == 120 || tag == 103 then
      let pax ← tarPax (data.extract start (start + length))
      nextTarEntry data next (if tag == 120 then pax else overrides)
    else if tag == 76 || tag == 75 then
      let value ← checkedTarText data start length
      let updated := if tag == 76 then {overrides with name := some value}
        else {overrides with target := some value}
      nextTarEntry data next updated
    else
      let leaf ← checkedTarText header 0 100
      let parent ← if (← tarText header 257 6) == "ustar" then checkedTarText header 345 155
        else pure ""
      let name := overrides.name.getD (if parent.isEmpty then leaf else parent ++ "/" ++ leaf)
      unless [0, 48, 49, 50, 53].contains tag do throw "unsupported tar member type"
      return some ⟨header, name, overrides.target, tag, start, length, next⟩
  else .error "truncated tar header"
termination_by data.size - offset
decreasing_by
  all_goals
    have := nextTarOffset_bounds offset length
    omega

private inductive TarExtraction where
  | link (path : Tar.MemberPath) (target : String) (hard : Bool)
  | directory (path : Tar.MemberPath) (mode : UInt32) (stamp : UInt64)
  | file (path : Tar.MemberPath) (mode : UInt32) (stamp : UInt64)

private def TarExtraction.display (op : TarExtraction) : String :=
  match op with
  | .file path .. | .link path .. => "/".intercalate path.parts
  | .directory path .. => "/".intercalate path.parts ++ "/"

/-- Apply the same mapping to archive members and hard-link references.
A substitution cannot hide an unsafe original path. -/
private def Tar.Options.destination (opts : Tar.Options) (raw : String) :
    Except String (Option Tar.MemberPath) := do
  if !opts.transforms.isEmpty then discard <| Tar.memberPath raw
  let some path ← Tar.strippedPath (← opts.transform raw) opts.strip | return none
  return some (match opts.top with
    | none => path
    | some dir => path.under dir)

/-- Only filesystem extraction checks link targets and file metadata. -/
private def TarEntry.extraction (entry : TarEntry) (opts : Tar.Options) :
    Except String (Option TarExtraction) := do
  let some path ← opts.destination entry.name |
    if entry.tag == 53 || opts.strip != 0 then return none
    throw "empty member name"
  if entry.tag != 53 && opts.top.any (·.parts == path.parts) then
    throw "cannot replace the top-level directory"
  if entry.tag == 49 || entry.tag == 50 then
    let value := entry.target.getD (← checkedTarText entry.header 157 100)
    return some (.link path value (entry.tag == 49))
  let mode := (← tarOctal (← tarText entry.header 100 8)).toUInt32
  let stamp := (← tarOctal (← tarText entry.header 136 12)).toUInt64
  if entry.tag == 53 then return some (.directory path mode stamp)
  return some (.file path mode stamp)

private def TarEntry.contents (entry : TarEntry) (data : ByteArray) : ByteArray :=
  data.extract entry.start (entry.start + entry.length)

#guard (tarPax "10 path=é\n".toUTF8).toOption.isNone

#guard
  let zeros := fun n => ByteArray.mk (Array.replicate n 0)
  -- PAX name, size 13 octal. Both checksums include eight spaces for their own field.
  let pax := zeros 124 ++ "13".toUTF8 ++ zeros 22 ++ "734".toUTF8 ++ zeros 5 ++ "x".toUTF8 ++
    zeros 355 ++ "11 path=é\n".toUTF8 ++ zeros 501
  let header := "a".toUTF8 ++ zeros 123 ++ "1".toUTF8 ++ zeros 23 ++ "622".toUTF8 ++ zeros 361
  let data := pax ++ header ++ "b".toUTF8 ++ zeros 511
  match nextTarEntry data 0 {}, nextTarEntry (header ++ zeros 511) 0 {} with
  | .ok (some entry), .error "truncated tar member" =>
    entry.name == "é" && entry.contents data == "b".toUTF8 && entry.next == 2048 &&
      (entry.extraction {}).toOption.isNone
  | _, _ => false

private def tarRegularFile (tag : UInt8) : Bool := tag == 0 || tag == 48

private def tarExactFile (tag : UInt8) (name operand : String) : Bool :=
  tarRegularFile tag && (name == operand || name == "./" ++ operand)

#guard tarExactFile 0 "control" "control" && tarExactFile 48 "./control" "control"
#guard !tarExactFile 48 "control/child" "control"
#guard ([49, 50, 53] : List UInt8).all fun tag => !tarExactFile tag "control" "control"

private def readTar (opts : Tar.Options) (data : ByteArray) (selection : Tar.Selection)
    (select : TarEntry → Tar.Matcher → Bool := fun entry rule => rule.accepts entry.name) :
    IO Unit := do
  let listing := opts.action == 't'
  let extract := !listing && !opts.stdout
  let mut offset := 0
  let mut missing := selection.members
  let mut dirs : List (Tar.MemberPath × UInt32 × UInt64) := []
  let mut links : Array (Tar.MemberPath × String × Bool) := #[]
  -- Map each destination to its original file name, or none for a directory.
  let mut extracted : Std.HashMap (List String) (Option (List String)) := {}
  repeat
    let some entry ← IO.ofExcept (nextTarEntry data offset {}) | break
    offset := entry.next
    let name := entry.name
    unless selection.members.isEmpty || selection.members.any (select entry) do continue
    missing := missing.filter (fun rule => !select entry rule)
    if selection.exclusions.any (·.accepts name) then continue
    if listing then
      IO.println (tarDisplayName name)
      continue
    if !extract then
      if opts.strip != 0 || !opts.transforms.isEmpty then
        if (← IO.ofExcept (opts.destination name)).isNone then continue
      if tarRegularFile entry.tag then writeStdout (entry.contents data)
      continue
    let some operation ← IO.ofExcept (entry.extraction opts) | continue
    if opts.verbose then
      IO.println (tarDisplayName (if opts.showTransformed then operation.display else name))
    match operation with
    | .link path target hard => links := links.push (path, target, hard)
    | .directory path mode stamp =>
      if ← tarMember path ByteArray.empty mode stamp .directory then
        dirs := (path, mode, stamp) :: dirs
      extracted := extracted.insert path.parts none
    | .file path mode stamp =>
      let original ← IO.ofExcept (Tar.checkName name >>= fun text => Tar.memberParts text)
      discard <| tarMember path (entry.contents data) mode stamp .file
      extracted := extracted.insert path.parts (some original)
  if let first :: _ := missing then throw (IO.userError s!"{first.raw}: not in archive")
  -- No archive-provided symlink can redirect the extraction of a regular file.
  for (name, target, hard) in links do
    let op ← IO.ofExcept do
      let text ← Tar.checkName target
      let missingTarget := s!"{"/".intercalate name.parts}: link target was not extracted"
      if hard then
        -- Check both names. A different member may have the same stripped
        -- destination, or the same normalized name but a different destination.
        let some source ← opts.destination target | throw missingTarget
        let some (some original) := extracted[source.parts]? | throw missingTarget
        unless original == (← Tar.memberParts text) do throw missingTarget
        return TarOperation.hardLink source
      -- Relative link text is never stripped. Resolve it from the final
      -- link location, which may now have fewer parent components.
      let link ← Tar.checkName (← opts.transform text.text)
      let depth := (opts.top.map (·.parts.length)).getD 0
      let resolved ← Tar.symlinkTarget name link depth
      unless extracted.contains resolved do throw missingTarget
      return TarOperation.symlink link
    discard <| tarMember name ByteArray.empty 0 0 op
  for (name, mode, stamp) in dirs do
    discard <| tarMember name ByteArray.empty mode stamp .finishDirectory

/-- Package metadata must be a regular file, never a link or a directory's children. -/
def Tar.printFile (data : ByteArray) (name : String) : IO Unit :=
  readTar { action := 'x', stdout := true } data (Tar.Selection.add {} {} name false)
    fun entry rule => tarExactFile entry.tag entry.name rule.raw

def runTar : Applet := fun prog args => do
  if let some code ← handleMetaFlags prog "tar -c|-x|-t [-f ARCHIVE] [MEMBER]..." args then return code
  try
    let mut parsed ← IO.ofExcept (Tar.parse args)
    repeat
      let some rest := parsed.afterNow | break
      let stamp ← UnixTime.Source.now.resolve
      parsed ← IO.ofExcept (Tar.parse rest (some (parsed.options, stamp)))
    let opts := parsed.options
    let selection : Tar.Selection ← if opts.action == 'c' then pure {} else tarSelection opts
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
        let data ← IO.ofExcept (codec.decode bytes)
        readTar opts data selection
    finally
      if opts.directory.isSome then IO.Process.setCurrentDir cwd
    return exitOk
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `tar`. -/
abbrev TarApplet := AppletTag "tar" runTar

end Lutils
