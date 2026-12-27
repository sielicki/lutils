-- SPDX-License-Identifier: Apache-2.0
import Lutils.Patch.Validate
import Lutils.Shared.TextApplet

namespace Lutils
namespace Patch

structure Options where
  strip : Option Nat
  target : Option String
  diff : String

def options (args : List String) : Except String Options := do
  let opts ← TextApplet.parseArgs args ["--dry-run"] ["-p", "-i"]
  unless opts.has "--dry-run" do throw "only --dry-run is supported"
  if opts.operands.length > 2 || (opts.operands.length == 2 && opts.options.any (fun p => p.1 == "-i")) then
    throw "too many operands"
  let strip ← if opts.options.any (fun p => p.1 == "-p") then
      some <$> TextApplet.parseNatural (opts.get "-p" "")
    else pure none
  return ⟨strip, opts.operands.head?, opts.get "-i" ((opts.operands[1]?).getD "-")⟩

def lines (bytes : ByteArray) : Except String (List String) := do
  if bytes.isEmpty then return []
  let some text := String.fromUTF8? bytes | throw "expected UTF-8 text"
  unless text.endsWith "\n" && !text.contains '\x00' do throw "expected newline-terminated text"
  return (text.dropEnd 1).copy.splitOn "\n"

private def pathParts (raw : String) (strip : Option Nat) : Except String (List String) := do
  let parts := raw.splitOn "/"
  if raw.startsWith "/" || parts.contains ".." then throw "unsafe patch path"
  let kept := parts.drop (strip.getD (parts.length - 1))
  if kept.isEmpty || kept.contains "" then throw "missing target path"
  return kept

structure Plan where
  target : String
  parents : List String
  creating : Bool
  hunks : List String

def plan (opts : Options) (rows : List String) : Except String Plan := do
  let oldHeader :: newHeader :: hunks := rows | throw "missing file headers"
  unless oldHeader.startsWith "--- " && newHeader.startsWith "+++ " do throw "expected unified diff"
  let fileName := fun (s : String) => ((s.drop 4).copy.splitOn "\t").headD ""
  let oldName := fileName oldHeader
  let newName := fileName newHeader
  if oldName == "" || newName == "" || newName == "/dev/null" then throw "expected a named output file"
  let creating := oldName == "/dev/null"
  if let some target := opts.target then return ⟨target, [], creating, hunks⟩
  let kept ← pathParts newName opts.strip
  return ⟨"/".intercalate kept, kept.dropLast, creating, hunks⟩

def readSource (job : Plan) : IO (Array String) := do
  let mut dir : System.FilePath := "."
  for part in job.parents do
    dir := dir / part
    if (← dir.symlinkMetadata).type != .dir then throw (IO.userError "expected a directory")
  let path : System.FilePath := job.target
  if job.creating then
    if ← path.pathExists then throw (IO.userError "target already exists")
    return #[]
  unless (← path.symlinkMetadata).type == .file do throw (IO.userError "expected a regular file")
  return (← IO.ofExcept (lines (← IO.FS.readBinFile path))).toArray

#guard (options ["-p1"]).toOption.isNone
#guard ((options ["--dry-run", "-p2", "src", "diff"]).toOption.map (·.strip)) == some (some 2)
#guard (pathParts "a/path/text" (some 1)).toOption == some ["path", "text"]
#guard (pathParts "a/../text" (some 1)).toOption.isNone
#guard (lines "missing newline".toUTF8).toOption.isNone

end Patch

def runPatch : Applet := TextApplet.run "patch --dry-run [-p N] [-i DIFF] [FILE [DIFF]]" fun args => do
  let opts ← IO.ofExcept (Patch.options args)
  let rows ← IO.ofExcept (Patch.lines (← readOperandBytes opts.diff))
  let job ← IO.ofExcept (Patch.plan opts rows)
  let source ← Patch.readSource job
  IO.ofExcept (Patch.checkHunks source job.hunks)
  IO.println ((if job.creating then "creating " else "patching file ") ++ job.target)
  return exitOk

abbrev PatchApplet := AppletTag "patch" runPatch

end Lutils
