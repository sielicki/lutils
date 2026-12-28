-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Backup
import Lutils.Shared.Cli
import Lutils.Shared.CopyFile
import Lutils.Shared.Destination
import Lutils.Shared.Filesystem
import Lutils.Shared.Mode
import Lutils.Shared.PathQuote
import Lutils.Shared.Posix

namespace Lutils

open System (FilePath)

namespace Install

open scoped TextApplet in
/-- Split short flags until a value-taking option consumes the rest, e.g. -Dpm644. -/
private def parseArgs (args : List String) : Except String TextApplet.Args := do
  let mut words := #[]
  let mut literal := false
  let mut value := false
  for arg in args do
    if literal || value then
      words := words.push arg
      value := false
    else if arg.startsWith "--" || !arg.startsWith "-" || arg == "-" then
      words := words.push arg
      literal := arg == "--"
      value := arg == "--mode" || arg == "--target-directory" || arg == "--strip-program" ||
        arg == "--suffix"
    else
      let (flags, rest) := arg.toList.tail.span (fun c => c != 'm' && c != 't' && c != 'S')
      for c in flags do words := words.push ("-" ++ String.singleton c)
      if !rest.isEmpty then
        words := words.push ("-" ++ String.ofList rest)
        value := rest.length == 1
  cli% (words.toList) ["-d", "--directory", "-D", "-T", "--no-target-directory", "-p",
    "--preserve-timestamps", "-v", "--verbose", "-c", "-s", "--strip",
    "-C", "--compare", "-b", "--backup" : optional, "-S" : required, "--suffix" : required,
    "-m" : required, "--mode" : required, "-t" : required, "--target-directory" : required,
    "--strip-program" : required]

open scoped Mode in
/-- Options are stored newest first. Parse only the winning mode, including the
`-m=755` spelling, and resolve symbolic permissions against an empty mode. -/
def permissions (options : List (String × String)) (dirs : Bool) : Except String UInt32 := do
  let spec ← match options.find? (fun p => p.1 == "-m" || p.1 == "--mode") with
    | none => pure (mode% "755")
    | some (_, raw) =>
      if raw.startsWith "=" then
        let digits := (raw.drop 1).copy
        Mode.parse (if digits.toNat?.isSome then digits else raw)
      else Mode.parse raw
  return (spec.apply 0 0 dirs).toUInt32

/-- Either mode spelling makes every older option irrelevant to permission selection,
even if the older mode would have failed to parse. -/
theorem permissions_override (newer older : List (String × String)) (key raw : String)
    (dirs : Bool) (h : key = "-m" ∨ key = "--mode") :
    permissions (newer ++ ((key, raw) :: older)) dirs =
      permissions (newer ++ [(key, raw)]) dirs := by
  rcases h with rfl | rfl <;> simp [permissions, List.find?_append]

private structure FileOptions where
  preserve : Bool
  strip : Option String
  compare : Bool
  backup : BackupOptions

private inductive Action where
  | directories (paths : List String)
  | files (dest : DestinationArgs) (createDir : Option FilePath) (options : FileOptions)

private structure Plan where
  mode : UInt32
  verbose : Bool
  action : Action

private def parse (args : List String) : Except String Plan := do
  let opts ← parseArgs args
  let dirs := opts.has "-d" || opts.has "--directory"
  let verbose := opts.has "-v" || opts.has "--verbose"
  let strip := if opts.has "-s" || opts.has "--strip" then
    some (opts.get "--strip-program" "strip") else none
  let exact := opts.has "-T" || opts.has "--no-target-directory"
  let mut target : Option String := none
  for (key, val) in opts.options do
    if key == "-t" || key == "--target-directory" then
      if target.isSome then throw "multiple target directories"
      target := some val
  let mode ← permissions opts.options dirs
  if opts.operands.isEmpty then throw "missing file operand"
  if dirs then
    if target.isSome || exact || strip.isSome then throw "incompatible directory options"
    return ⟨mode, verbose, .directories opts.operands⟩
  if exact && target.isSome then throw "incompatible target options"
  let compare := opts.has "-C" || opts.has "--compare"
  if compare && strip.isSome then
    throw "options --compare (-C) and --strip are mutually exclusive\nTry 'install --help' for more information."
  let suffix := (opts.options.find? (fun p => p.1 == "-S" || p.1 == "--suffix")).map Prod.snd
  let control := opts.options.lookup "--backup"
  let enabled := opts.has "-b" || opts.has "--backup" || control.isSome || suffix.isSome
  let backup : BackupOptions := { enabled, control, suffix }
  let createDir : Option FilePath := if !opts.has "-D" then none else
    match target, opts.operands with
    | some dir, _ => some dir
    | none, [_, dst] => (dst : FilePath).parent
    | _, _ => none
  let dest : DestinationArgs := ⟨[], opts.operands, target, exact⟩
  let preserve := opts.has "-p" || opts.has "--preserve-timestamps"
  return ⟨mode, verbose, .files dest createDir { preserve, strip, compare, backup }⟩

#guard (Plan.mode <$> parse ["src", "dst"]) = .ok 0o755
#guard (parse ["-d", "--", "-m888", "--"]).toOption.any fun p =>
  match p.action with
  | .directories paths => p.mode == 0o755 && paths == ["-m888", "--"]
  | _ => false
#guard (parse ["--mode=888", "-Dpm=640", "src", "out/file"]).toOption.any fun p =>
  match p.action with
  | .files _ dir opts => p.mode == 0o640 && dir == some "out" && opts.preserve
  | _ => false
#guard (parse ["-Dstbin", "--strip-program=tool", "--", "-d"]).toOption.any fun p =>
  match p.action with
  | .files dest dir opts => dest.files == ["-d"] && dir == some "bin" && opts.strip == some "tool"
  | _ => false
#guard (parse ["-DvbCS.old", "input", "bin/out"]).toOption.any fun p =>
  match p.action with
  | .files _ _ opts => opts.compare && opts.backup.enabled && opts.backup.suffix == some ".old"
  | _ => false
#guard (Plan.mode <$> parse ["-m888", "--mode=a+X", "-d", "out"]) = .ok 0o111
#guard (Plan.mode <$> parse ["-m888", "--mode"]) = .error "missing value for --mode"
#guard (Plan.mode <$> parse ["-m888", "-ta", "--target-directory=b"]) =
  .error "multiple target directories"
#guard (Plan.mode <$> parse ["-m644", "--mode=888"]) = .error "invalid octal mode"
#guard (Plan.mode <$> parse ["-ds"]) = .error "missing file operand"
#guard (Plan.mode <$> parse ["-ds", "out"]) = .error "incompatible directory options"
#guard (Plan.mode <$> parse ["-Ttbin", "src"]) = .error "incompatible target options"
#guard (parse ["-Cs", "src", "dst"]).toOption.isNone

/-- The sticky bit is the lowest bit above the nine ordinary permissions. -/
private def specialModeThreshold : Nat := Mode.stickyMask

/-- Comparison never follows the destination through a symbolic link. A special
permission bit on either file or the requested mode also forces installation. -/
def comparable (src dst : FileStat) (mode : UInt32) : Bool :=
  FileStat.typeBits src.mode == FileStat.regularType &&
  FileStat.typeBits dst.mode == FileStat.regularType &&
  src.permissions < specialModeThreshold && mode.toNat < specialModeThreshold &&
  dst.permissions == mode.toNat && src.size == dst.size

theorem comparable_regular (src dst : FileStat) (mode : UInt32)
    (h : comparable src dst mode = true) :
    FileStat.typeBits src.mode = 0o100000 ∧ FileStat.typeBits dst.mode = 0o100000 ∧
      dst.permissions = mode.toNat ∧ dst.permissions < 0o1000 ∧ src.size = dst.size := by
  simp only [comparable, Bool.and_eq_true, beq_iff_eq, and_assoc] at h
  obtain ⟨srcType, dstType, _, ordinary, perms, size⟩ := h
  have bound : mode.toNat < specialModeThreshold := of_decide_eq_true ordinary
  exact ⟨srcType, dstType, perms, perms.symm ▸ bound, size⟩

#guard
  let file : FileStat := ⟨1, 2, 0o100755, 1, 0, 0, 42, 1, 0, none⟩
  comparable file file 0o755 && !comparable file { file with mode := 0o120755 } 0o755 &&
    !comparable { file with mode := 0o104755 } file 0o755 &&
    !comparable file { file with mode := 0o101000 } 0o1000

private def sameFile (a b : FileStat) : Bool :=
  a.device == b.device && a.inode == b.inode

/-- Ignore access time, since the comparison itself may change it. -/
private def verify (expected actual : FileStat.Snapshot) : IO Unit := do
  let a := expected.info
  let b := actual.info
  unless sameFile a b && a.mode == b.mode && a.uid == b.uid && a.gid == b.gid &&
      a.size == b.size && a.modified == b.modified && expected.modifiedNs == actual.modifiedNs do
    throw (IO.userError "file changed during installation")

private def sameContents (input output : UInt32) : IO Bool := do
  repeat
    let bytes ← CopyFile.readChunk input
    if bytes != (← CopyFile.readChunk output) then return false
    if bytes.isEmpty then break
  return true

private def unchanged (src dst : FilePath) (source target : FileStat.Snapshot)
    (mode : UInt32) (preserve : Bool) : IO Bool := do
  unless comparable source.info target.info mode do return false
  unless toString target.info.uid == (← Posix.identity .uid) &&
      toString target.info.gid == (← Posix.identity .gid) do return false
  -- Nonblocking opens allow us to reject a swapped-in FIFO before reading.
  Descriptor.withFd (← CopyFile.openInput src.toString true) fun input => do
    verify source (← FileStat.fstat input)
    -- An unreadable destination can still be replaced in a writable directory.
    let .ok fd ← (CopyFile.openInput dst.toString true).toBaseIO | return false
    Descriptor.withFd fd fun output => do
      verify target (← FileStat.fstat output)
      unless ← sameContents input output do return false
      verify source (← FileStat.snapshot src.toString true)
      verify target (← FileStat.snapshot dst.toString false)
      if preserve then (CopyFile.Stat.ofSnapshot source).applyTimes (.inl output)
      return true

private def createDirectory (dir : FilePath) (mode : UInt32) (verbose : Bool) : IO Unit := do
  Filesystem.createDirMode dir.toString mode false
  if verbose then
    IO.println s!"install: creating directory {shellQuotePath dir.toString (← unicodeLocale)}"

/-- Create missing ancestors from the top down. Only the final -d operand
gets the requested mode, and existing ancestors retain their permissions. -/
private def createParents (path : FilePath) (verbose : Bool) : IO Unit := do
  let mut pending : List FilePath := []
  let mut next := some path
  repeat
    let some dir := next | break
    if ← dir.isDir then break
    pending := dir :: pending
    next := dir.parent
  for dir in pending do
    unless ← dir.isDir do createDirectory dir 0o755 verbose

private def installDirectory (path : FilePath) (mode : UInt32) (verbose : Bool) : IO Unit := do
  let dir : FilePath := stripTrailingSlashes path.toString
  if let some parent := dir.parent then createParents parent verbose
  if ← dir.isDir then
    if (← dir.symlinkMetadata).type == .symlink then
      throw (IO.userError "refusing to change mode through a symlink")
    Posix.setMode dir.toString mode
  else createDirectory dir mode verbose

private def writeNew (opts : FileOptions) (mode : UInt32) (src path : FilePath) : IO Unit := do
  let times := if opts.preserve then src.toString else ""
  if let some cmd := opts.strip then
    -- The strip program may rewrite its private input by rename.
    IO.FS.withTempDir fun dir => do
      let staged := dir / "object"
      CopyFile.install src.toString staged.toString 0o600 ""
      let child ← IO.Process.spawn { cmd, args := #[staged.toString] }
      if (← child.wait) != 0 then throw (IO.userError "strip failed")
      CopyFile.install staged.toString path.toString mode times
  else CopyFile.install src.toString path.toString mode times

/-- Finish the new file before moving any existing entry. Rename beside the
destination so neither symlink referents nor hard-linked siblings are modified. -/
private def replace (opts : FileOptions) (backup : Backup) (mode : UInt32)
    (src path : FilePath) (source target : FileStat.Snapshot) : IO (Option FilePath) := do
  let suffix := hexEncode (← IO.getRandomBytes 16)
  let dir := path.parent.getD "." / s!".lutils-install-{suffix}"
  Filesystem.createDirMode dir.toString 0o700 false
  let staged := dir / "new"
  try
    writeNew { opts with preserve := false } mode src staged
    -- Comparison may have updated the source access time.
    if opts.preserve then (CopyFile.Stat.ofSnapshot source).applyTimes (.inr staged.toString)
    verify source (← FileStat.snapshot src.toString true)
    verify target (← FileStat.snapshot path.toString false)
    let saved ← backup.moveAside src path
    try
      if backup.enabled then IO.FS.renameIfNew staged path
      else IO.FS.rename staged path
    catch e =>
      Backup.restore saved path
      throw e
    return saved
  finally
    if ← staged.pathExists then IO.FS.removeFile staged
    IO.FS.removeDir dir

private def installOne (prog : String) (mode : UInt32) (verbose : Bool)
    (opts : FileOptions) (backup : Backup) (src path : FilePath) : IO UInt32 := do
  try
    let unicode ← unicodeLocale
    let quote := fun p : FilePath => shellQuotePath p.toString unicode
    let mut replaced := false
    let mut saved : Option FilePath := none
    if opts.compare || backup.enabled then
      match ← path.symlinkMetadata.toBaseIO with
      | .error (.noFileOrDirectory ..) => pure ()
      | .error e => throw e
      | .ok md =>
        if md.type == .dir then throw (IO.userError "Is a directory")
        let source ← FileStat.snapshot src.toString true
        let target ← FileStat.snapshot path.toString false
        if opts.compare then
          if ← unchanged src path source target mode opts.preserve then return exitOk
        if sameFile source.info target.info ||
            sameFile (← FileStat.read src.toString false) target.info then
          reportError prog s!"{quote src} and {quote path} are the same file"
          return exitFail
        saved ← replace opts backup mode src path source target
        replaced := true
    unless replaced do writeNew opts mode src path
    if verbose then
      if replaced && saved.isNone then IO.println s!"removed {quote path}"
      let note := (saved.map fun f => s!" (backup: {quote f})").getD ""
      IO.println s!"{quote src} -> {quote path}{note}"
    return exitOk
  catch e =>
    reportFileError prog path.toString e
    return exitFail

end Install

def runInstall : Applet := fun prog args => do
  let usage := "install [-bCDpsTv] [-S SUFFIX] [-t DIR] [-m MODE] SOURCE... DEST | install -d [-m MODE] DIR..."
  if let some code ← handleMetaFlags prog usage args then return code
  try
    let plan ← IO.ofExcept (Install.parse args)
    match plan.action with
    | .directories paths =>
      for path in paths do Install.installDirectory path plan.mode plan.verbose
      return exitOk
    | .files dest createDir opts =>
      let backup ← opts.backup.resolve
      if opts.compare && plan.mode.toNat >= Install.specialModeThreshold then
        reportError prog "the --compare (-C) option is ignored when you specify a mode with non-permission bits"
      if let some dir := createDir then Install.createParents dir plan.verbose
      dest.forSources prog (Install.installOne prog plan.mode plan.verbose opts backup)
  catch e =>
    reportError prog (describeError e)
    return exitFail

/-- Standalone entry point for `install`. -/
abbrev InstallApplet := AppletTag "install" runInstall

end Lutils
