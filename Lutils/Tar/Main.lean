-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Octal
import Lutils.Tar.Create
import Lutils.Tar.Format
import Lutils.Tar.Member
import Std.Data.HashMap

namespace Lutils

private def tarText (header : ByteArray) (field : Tar.HeaderField) : Except String String := do
  let bytes := (header.extract field.offset field.stop).toList.takeWhile (· != 0)
  let some value := String.fromUTF8? (ByteArray.mk bytes.toArray)
    | throw "invalid UTF-8 tar header"
  return value

private def tarOctal (raw : String) : Except String Nat := do
  let digits := raw.trimAscii.copy
  if digits.isEmpty then throw "empty numeric field"
  (Octal.parse digits.toList).mapError fun _ => "invalid octal tar field"

#guard (tarOctal " 000011 ").toOption == some 9
#guard (tarOctal "018").toOption.isNone

private def checkTarHeader (header : ByteArray) : Except String Unit := do
  let field := Tar.HeaderField.checksum
  let expected ← tarOctal (← tarText header field)
  let mut sum := 0
  for h : i in [:header.size] do
    let byte := header[i]'h.2.1
    sum := sum + (if i >= field.offset && i < field.stop then ' '.toNat else byte.toNat)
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

-- Use all three digits so a following digit in the filename is unambiguous.
private def tarEscapedByte (byte : UInt8) : String :=
  "\\" ++ padLeft Octal.byteDigits '0' (String.ofList (Nat.toDigits Octal.radix byte.toNat))

#guard ([0, 31, 127, 255] : List UInt8).map tarEscapedByte == ["\\000", "\\037", "\\177", "\\377"]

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
          out := out ++ tarEscapedByte byte
      else out := out.push c
  return out

private def checkedTarText (header : ByteArray) (field : Tar.HeaderField) : Except String String := do
  let name ← tarText header field
  if (header.extract (field.offset + name.utf8ByteSize) field.stop).toList.any (· != 0) then
    throw "nonzero data after tar name"
  return name

private structure TarOverrides where
  name : Option String := none
  target : Option String := none

private def paxLengthScanLimit : Nat := 24

/-- PAX lengths count bytes, including the length prefix and newline. -/
private def tarPax (data : ByteArray) : Except String TarOverrides := do
  let mut overrides : TarOverrides := {}
  let mut pos := 0
  while pos < data.size do
    let raw := data.extract pos (pos + paxLengthScanLimit)
    let digits := (raw.toList.takeWhile (· != ' '.toNat.toUInt8)).toArray
    let some size := (String.fromUTF8? (ByteArray.mk digits)).bind String.toNat?
      | throw "invalid PAX length"
    if size ≤ digits.size + 2 || pos + size > data.size ||
        data[pos + size - 1]? != some '\n'.toNat.toUInt8 then
      throw "truncated PAX entry"
    let some record := String.fromUTF8? (data.extract (pos + digits.size + 1) (pos + size - 1))
      | throw "invalid UTF-8 PAX entry"
    if record.startsWith "path=" then
      overrides := {overrides with name := some (record.drop "path=".length).copy}
    if record.startsWith "linkpath=" then
      overrides := {overrides with target := some (record.drop "linkpath=".length).copy}
    if record.startsWith "GNU.sparse." || record.startsWith "size=" then
      throw "unsupported PAX layout"
    pos := pos + size
  return overrides

/-- Skip the header and round the payload up to whole blocks. -/
private def nextTarOffset (offset length : Nat) : Nat :=
  offset + Tar.blockSize + ((length + (Tar.blockSize - 1)) / Tar.blockSize) * Tar.blockSize

/-- Padding never hides payload bytes or consumes an extra block. -/
private theorem nextTarOffset_bounds (offset length : Nat) :
    offset + Tar.blockSize + length ≤ nextTarOffset offset length ∧
    nextTarOffset offset length < offset + Tar.blockSize + length + Tar.blockSize ∧
    nextTarOffset offset length % Tar.blockSize = offset % Tar.blockSize := by
  unfold nextTarOffset Tar.blockSize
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
  if h : offset + Tar.blockSize ≤ data.size then do
    let start := offset + Tar.blockSize
    let header := data.extract offset start
    if header.toList.all (· == 0) then return none
    checkTarHeader header
    let length ← tarOctal (← tarText header .size)
    let tag := data[offset + Tar.typeFlagOffset]'(by
      have : Tar.typeFlagOffset < Tar.blockSize := by decide
      omega)
    let next := nextTarOffset offset length
    if next > data.size then throw "truncated tar member"
    if tag == Tar.Tag.pax || tag == Tar.Tag.globalPax then
      let pax ← tarPax (data.extract start (start + length))
      nextTarEntry data next (if tag == Tar.Tag.pax then pax else overrides)
    else if tag == Tar.Tag.gnuLongName || tag == Tar.Tag.gnuLongLink then
      let value ← checkedTarText data ⟨start, length⟩
      let updated := if tag == Tar.Tag.gnuLongName then {overrides with name := some value}
        else {overrides with target := some value}
      nextTarEntry data next updated
    else
      let leaf ← checkedTarText header .name
      let parent ← if (← tarText header .magic) == "ustar" then checkedTarText header .namePrefix
        else pure ""
      let name := overrides.name.getD (if parent.isEmpty then leaf else parent ++ "/" ++ leaf)
      unless [Tar.Tag.legacyFile, Tar.Tag.file, Tar.Tag.hardLink, Tar.Tag.symlink,
          Tar.Tag.directory].contains tag do throw "unsupported tar member type"
      return some ⟨header, name, overrides.target, tag, start, length, next⟩
  else .error "truncated tar header"
termination_by data.size - offset
decreasing_by
  all_goals
    have bounds := nextTarOffset_bounds offset length
    have : 0 < Tar.blockSize := by decide
    omega

private inductive TarExtraction where
  | link (path : Tar.MemberPath) (target : String) (hard : Bool)
  | directory (path : Tar.MemberPath) (attrs : Tar.Metadata)
  | file (path : Tar.MemberPath) (attrs : Tar.Metadata)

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
private def TarEntry.extraction (entry : TarEntry) (opts : Tar.Options) (mask : Nat) :
    Except String (Option TarExtraction) := do
  let some path ← opts.destination entry.name |
    if entry.tag == Tar.Tag.directory || opts.strip != 0 then return none
    throw "empty member name"
  if entry.tag != Tar.Tag.directory && opts.top.any (·.parts == path.parts) then
    throw "cannot replace the top-level directory"
  if entry.tag == Tar.Tag.hardLink || entry.tag == Tar.Tag.symlink then
    let value := entry.target.getD (← checkedTarText entry.header .linkName)
    return some (.link path value (entry.tag == Tar.Tag.hardLink))
  let mode ← tarOctal (← tarText entry.header .mode)
  let stamp : Option UInt64 ← if opts.touch then pure none
    else do
      let seconds ← tarOctal (← tarText entry.header .mtime)
      pure (some seconds.toUInt64)
  let attrs := Tar.metadata mode mask stamp
  if entry.tag == Tar.Tag.directory then return some (.directory path attrs)
  return some (.file path attrs)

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
      (entry.extraction {} 0).toOption.isNone
  | _, _ => false

private def tarRegularFile (tag : UInt8) : Bool :=
  tag == Tar.Tag.legacyFile || tag == Tar.Tag.file

private def tarExactFile (tag : UInt8) (name operand : String) : Bool :=
  tarRegularFile tag && (name == operand || name == "./" ++ operand)

#guard tarExactFile 0 "control" "control" && tarExactFile 48 "./control" "control"
#guard !tarExactFile 48 "control/child" "control"
#guard ([49, 50, 53] : List UInt8).all fun tag => !tarExactFile tag "control" "control"

private structure PendingFile where
  path : Tar.MemberPath
  attrs : Tar.Metadata
  start : Nat
  stop : Nat

private def readTar (opts : Tar.Options) (data : ByteArray) (selection : Tar.Selection)
    (select : TarEntry → Tar.Matcher → Bool := fun entry rule => rule.accepts entry.name) :
    IO Unit := do
  let listing := opts.action == 't'
  let extract := !listing && !opts.stdout
  let mask ← if extract && !opts.samePermissions then Filesystem.currentMask else pure 0
  let mut offset := 0
  let mut missing := selection.members
  let mut dirs : List (Tar.MemberPath × Tar.Metadata) := []
  let mut files : Array PendingFile := #[]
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
    let some operation ← IO.ofExcept (entry.extraction opts mask.toNat) | continue
    if opts.verbose then
      IO.println (tarDisplayName (if opts.showTransformed then operation.display else name))
    match operation with
    | .link path target hard => links := links.push (path, target, hard)
    | .directory path attrs =>
      dirs := (path, attrs) :: dirs
      extracted := extracted.insert path.parts none
    | .file path attrs =>
      let original ← IO.ofExcept (Tar.checkName name >>= fun text => Tar.memberParts text)
      files := files.push ⟨path, attrs, entry.start, entry.start + entry.length⟩
      extracted := extracted.insert path.parts (some original)
  -- A child may precede its directory header. Create explicit directories
  -- privately, parent first, before a child could create an implicit parent.
  -- Keep only offsets into the archive until each file is written.
  let ordered := dirs.reverse.mergeSort fun a b => compare a.1.parts b.1.parts != .gt
  let mut created : List (Tar.MemberPath × Tar.Metadata) := []
  for (path, attrs) in ordered do
    if ← Tar.install path .directory then created := (path, attrs) :: created
  for file in files do
    discard <| Tar.install file.path (.file (data.extract file.start file.stop) file.attrs)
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
        return Tar.Operation.hardLink source
      -- Relative link text is never stripped. Resolve it from the final
      -- link location, which may now have fewer parent components.
      let link ← Tar.checkName (← opts.transform text.text)
      let depth := (opts.top.map (·.parts.length)).getD 0
      let resolved ← Tar.symlinkTarget name link depth
      unless extracted.contains resolved do throw missingTarget
      return Tar.Operation.symlink link
    discard <| Tar.install name op
  for (name, attrs) in created do
    discard <| Tar.install name (.finishDirectory attrs)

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
