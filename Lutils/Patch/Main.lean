-- SPDX-License-Identifier: Apache-2.0
import Lutils.Patch.Validate
import Lutils.Shared.Cli
import Lutils.Shared.CopyFile
import Lutils.Shared.Filesystem
import Lutils.Shared.TextApplet

namespace Lutils
namespace Patch

structure Options where
  strip : Option Nat
  target : Option String
  diff : String
  dryRun : Bool
  policy : Policy
  deriving BEq

open scoped TextApplet in
def options (args : List String) : Except String Options := do
  let opts ← cli% args ["--dry-run", "-N", "-f", "-p" : required, "-i" : required]
  let (target, diff) ← match opts.operands, opts.options.lookup "-i" with
    | [], input => pure (none, input.getD "-")
    | [file], input => pure (some file, input.getD "-")
    | [file, diff], none => pure (some file, diff)
    | _, _ => throw "too many operands"
  let strip ← (opts.options.lookup "-p").mapM TextApplet.parseNatural
  let policy := if opts.has "-N" then Policy.forward
    else if opts.has "-f" then Policy.force else Policy.strict
  return { strip, target, diff, dryRun := opts.has "--dry-run", policy }

def lines (bytes : ByteArray) : Except String (List String) := do
  if bytes.isEmpty then return []
  let some text := String.fromUTF8? bytes | throw "expected UTF-8 text"
  unless text.endsWith "\n" && !text.contains '\x00' do throw "expected newline-terminated text"
  return (text.dropEnd 1).copy.splitOn "\n"

private def pathParts (raw : String) (strip : Option Nat) : Except String (List String) := do
  -- Stripping a quoted path could discard its opening quote and select a
  -- different file. Reject unsupported labels before removing any prefix.
  if raw.startsWith "\"" || raw.startsWith "'" ||
      raw.toList.any (fun c => c.toNat < 32 || (127 ≤ c.toNat && c.toNat < 160)) then
    throw "unsupported patch filename"
  let parts := raw.splitOn "/"
  if raw.startsWith "/" || parts.contains ".." || parts.contains "" then throw "unsafe patch path"
  let kept := parts.drop (strip.getD (parts.length - 1))
  if kept.isEmpty then throw "missing target path"
  return kept

structure Plan where
  parts : List String
  creating : Bool
  hunks : List String

def plan (opts : Options) (bytes : ByteArray) : Except String Plan := do
  let rows ← lines bytes
  let oldHeader :: newHeader :: hunks := rows | throw "missing file headers"
  unless oldHeader.startsWith "--- " && newHeader.startsWith "+++ " do throw "expected unified diff"
  let fileName := fun (s : String) => ((s.drop 4).copy.splitOn "\t").headD ""
  let oldName := fileName oldHeader
  let newName := fileName newHeader
  if oldName == "" || newName == "" || newName == "/dev/null" then throw "expected a named output file"
  let creating := oldName == "/dev/null"
  let strip := if opts.target.isSome then some 0 else opts.strip
  let dest ← pathParts newName strip
  unless creating do
    let src ← pathParts oldName strip
    -- Dry runs may use historical labels. Never infer a rename for a write.
    if !opts.dryRun && opts.target.isNone && src != dest then throw "cannot rename a patch target"
  let parts ← match opts.target with
    | some target => pathParts target (some 0)
    | none => pure dest
  return { parts, creating, hunks }

open System (FilePath)

/-- Open each directory with O_NOFOLLOW. Resolve the next component relative
to the open descriptor so a swapped parent cannot redirect the write. -/
private def withTarget {α : Type} (parts : List String) (use : FilePath → IO α) : IO α :=
  walk "." parts
where
  walk (dir : FilePath) : List String → IO α
    | [] => throw (IO.userError "missing target path")
    | [name] => use (dir / name)
    | part :: rest => do
      let fd ← CopyFile.openDirectory (dir / part).toString
      Descriptor.withFd fd fun parent => walk s!"/dev/fd/{parent}" rest

/-- Only publish a complete new file, and never replace an entry that appeared
after the initial check, including a dangling symbolic link. -/
private def createFile (path : FilePath) (contents : ByteArray) : IO Unit := do
  let suffix := hexEncode (← IO.getRandomBytes 16)
  let tmp := path.parent.getD "." / s!".lutils-patch-{suffix}"
  let mask ← Filesystem.currentMask
  let some fd ← CopyFile.create tmp.toString | throw (IO.userError "temporary file exists")
  try
    Descriptor.withFd fd (checkClose := true) fun output => do
      CopyFile.writeChunk output contents
      CopyFile.setMode output (0o666 &&& (0o777 ^^^ mask))
    IO.FS.renameIfNew tmp path
  catch e =>
    IO.FS.removeFile tmp
    throw e

private def sameSource (a b : CopyFile.Stat) : Bool :=
  a.device == b.device && a.inode == b.inode && a.mode == b.mode &&
    a.modified == b.modified && a.modifiedNs == b.modifiedNs && b.regular

def execute (job : Plan) (opts : Options) : IO (Option String) :=
  withTarget job.parts fun path => do
    if job.creating then
      match ← path.symlinkMetadata.toBaseIO with
      | .ok _ => throw (IO.userError "target already exists")
      | .error (.noFileOrDirectory ..) => pure ()
      | .error e => throw e
      let result ← IO.ofExcept (checkHunks #[] job.hunks)
      unless opts.dryRun do createFile path (unlinesOf result.toList true).toUTF8
      return none
    let before ← CopyFile.statPath path.toString false
    unless before.regular do throw (IO.userError "expected a regular file")
    if !opts.dryRun && before.mode &&& 0o7000 != 0 then
      throw (IO.userError "cannot preserve special mode bits")
    Descriptor.withFd (← CopyFile.openInput path.toString true) fun fd => do
      unless sameSource before (← CopyFile.stat fd) do throw (IO.userError "target changed")
      let input ← IO.FS.Handle.mk s!"/dev/fd/{fd}" .read
      let bytes ← (IO.FS.Stream.ofHandle input).readBinToEnd
      let source := (← IO.ofExcept (lines bytes)).toArray
      let result ← match ← IO.ofExcept (applyHunks source job.hunks opts.policy) with
        | .updated result => pure result
        | .rejected message => return some message
      unless opts.dryRun || (opts.policy == .forward && result == source) do
        unless sameSource before (← CopyFile.statPath path.toString false) do
          throw (IO.userError "target changed")
        Filesystem.replaceFile input path.toString "" (unlinesOf result.toList true).toUTF8
      return none

#guard (options ["-p1"]).toOption == some ⟨some 1, none, "-", false, .strict⟩
#guard (options ["-p1", "-N", "-f"]).toOption == some ⟨some 1, none, "-", false, .forward⟩
#guard (options ["-f", "--dry-run"]).toOption == some ⟨none, none, "-", true, .force⟩
#guard (options ["--dry-run"]).toOption == some ⟨none, none, "-", true, .strict⟩
#guard (options ["--dry-run", "-i", "diff"]).toOption == some ⟨none, none, "diff", true, .strict⟩
#guard (options ["--dry-run", "-p2", "src", "diff"]).toOption ==
  some ⟨some 2, some "src", "diff", true, .strict⟩
#guard (options ["--dry-run", "-p1", "-p", "0", "-iold", "-i", "new", "--", "-f"]).toOption ==
  some ⟨some 0, some "-f", "new", true, .strict⟩
#guard (options ["--dry-run", "-i"]).toOption.isNone
#guard (options ["--dry-run", "-pbad"]).toOption.isNone
#guard match options ["--dry-run", "-pbad", "-ix", "file", "diff"] with
  | .error msg => msg == "too many operands"
  | .ok _ => false
#guard (pathParts "a/path/text" (some 1)).toOption == some ["path", "text"]
#guard (pathParts "a/../text" (some 1)).toOption.isNone
#guard (pathParts "\"a/dir/file\"" (some 1)).toOption.isNone
#guard (pathParts "b/file\r" (some 1)).toOption.isNone
#guard ((plan ⟨some 1, none, "-", false, .strict⟩
    "--- a/file\told time\n+++ b/file\tnew time\n".toUTF8).toOption.map Plan.parts) ==
  some ["file"]
#guard (lines "missing newline".toUTF8).toOption.isNone

end Patch

def runPatch : Applet :=
  TextApplet.run "patch [--dry-run] [-N] [-f] [-p N] [-i DIFF] [FILE [DIFF]]" fun args => do
    let opts ← IO.ofExcept (Patch.options args)
    let bytes ← readOperandBytes opts.diff
    let job ← IO.ofExcept (Patch.plan opts bytes)
    let rejected ← Patch.execute job opts
    IO.println ((if job.creating then "creating " else "patching file ") ++ "/".intercalate job.parts)
    if let some message := rejected then
      IO.eprintln message
      return exitFail
    return exitOk

abbrev PatchApplet := AppletTag "patch" runPatch

end Lutils
