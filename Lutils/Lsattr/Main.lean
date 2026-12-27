-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.TextApplet

namespace Lutils

@[extern "lu_inode_flags"] private opaque inodeFlags (path : @& String) : IO UInt32

-- The compact columns follow lsattr display order, not kernel bit order.
private def attributeColumns : List (UInt32 × Char) := [
  (0x00000001, 's'), (0x00000002, 'u'), (0x00000008, 'S'), (0x00010000, 'D'),
  (0x00000010, 'i'), (0x00000020, 'a'), (0x00000040, 'd'), (0x00000080, 'A'),
  (0x00000004, 'c'), (0x00000800, 'E'), (0x00004000, 'j'), (0x00001000, 'I'),
  (0x00008000, 't'), (0x00020000, 'T'), (0x00080000, 'e'), (0x00800000, 'C'),
  (0x40000000, 'F'), (0x10000000, 'N'), (0x20000000, 'P'), (0x00100000, 'V')]

private def printInodeFlags (path : System.FilePath) : IO Unit := do
  match ← (inodeFlags path.toString).toBaseIO with
  | .error e => reportError "lsattr" s!"reading {path}: {describeError e}"
  | .ok flags =>
    let columns := attributeColumns.map fun (mask, letter) =>
      if flags &&& mask == 0 then '-' else letter
    IO.println s!"{String.ofList columns} {path}"

private def listInodeFlags (path : System.FilePath) (directory : Bool) : IO Unit := do
  match ← path.symlinkMetadata.toBaseIO with
  | .error e => reportError "lsattr" s!"can't stat '{path}': {describeError e}"
  | .ok info =>
    if info.type == .dir && !directory then
      for entry in ← path.readDir do
        if entry.fileName.startsWith "." then continue
        match ← entry.path.symlinkMetadata.toBaseIO with
        | .error e => reportError "lsattr" s!"can't stat '{entry.path}': {describeError e}"
        | .ok child =>
          if child.type == .file || child.type == .dir then printInodeFlags entry.path
    else if info.type == .file || info.type == .dir then
      printInodeFlags path
    else
      reportError "lsattr" s!"unsupported file type: {path}"

def runLsattr : Applet := TextApplet.run "lsattr [-d] [FILE]..." fun args => do
  let opts ← TextApplet.parse args ["-d"] []
  let files := if opts.operands.isEmpty then ["."] else opts.operands
  for file in files do listInodeFlags (System.FilePath.mk file) (opts.has "-d")
  -- BusyBox continues past individual file diagnostics and exits successfully.
  return exitOk

abbrev LsattrApplet := AppletTag "lsattr" runLsattr

end Lutils
