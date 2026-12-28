-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Cli
import Lutils.Shared.TextApplet

namespace Lutils
namespace Lsattr

open scoped TextApplet in
def parse (args : List String) : Except String (Bool × List String) := do
  let opts ← cli% args ["-d"]
  return (opts.has "-d", if opts.operands.isEmpty then ["."] else opts.operands)

#guard (parse ["-d"]).toOption == some (true, ["."])
#guard (parse ["file", "--", "-d"]).toOption == some (false, ["file", "-d"])
#guard (parse ["-x"]).toOption.isNone

def attributeColumns : List (UInt32 × Char) :=
  -- FS_IOC_GETFLAGS masks in the order defined by <linux/fs.h>.
  let secureDeletion : UInt32 := 0x00000001
  let undelete : UInt32 := 0x00000002
  let compressed : UInt32 := 0x00000004
  let syncUpdates : UInt32 := 0x00000008
  let immutable : UInt32 := 0x00000010
  let appendOnly : UInt32 := 0x00000020
  let noDump : UInt32 := 0x00000040
  let noAtime : UInt32 := 0x00000080
  let encrypted : UInt32 := 0x00000800
  let indexedDirectory : UInt32 := 0x00001000
  let journalData : UInt32 := 0x00004000
  let noTailMerging : UInt32 := 0x00008000
  let syncDirectory : UInt32 := 0x00010000
  let topDirectory : UInt32 := 0x00020000
  let extents : UInt32 := 0x00080000
  let verity : UInt32 := 0x00100000
  let noCopyOnWrite : UInt32 := 0x00800000
  let inlineData : UInt32 := 0x10000000
  let projectInherit : UInt32 := 0x20000000
  let caseFold : UInt32 := 0x40000000
  -- Compact lsattr display order.
  [(secureDeletion, 's'), (undelete, 'u'), (syncUpdates, 'S'), (syncDirectory, 'D'),
   (immutable, 'i'), (appendOnly, 'a'), (noDump, 'd'), (noAtime, 'A'),
   (compressed, 'c'), (encrypted, 'E'), (journalData, 'j'), (indexedDirectory, 'I'),
   (noTailMerging, 't'), (topDirectory, 'T'), (extents, 'e'), (noCopyOnWrite, 'C'),
   (caseFold, 'F'), (inlineData, 'N'), (projectInherit, 'P'), (verity, 'V')]

def renderFlags (flags : UInt32) : String :=
  String.ofList <| attributeColumns.map fun (mask, letter) =>
    if flags &&& mask = 0 then '-' else letter

theorem renderFlags_length (flags : UInt32) : (renderFlags flags).length = 20 := by
  simp [renderFlags, attributeColumns]

/-- A letter appears exactly when a corresponding attribute bit is set. -/
theorem mem_renderFlags (flags : UInt32) (letter : Char) (hne : letter ≠ '-') :
    letter ∈ (renderFlags flags).toList ↔
      ∃ mask, (mask, letter) ∈ attributeColumns ∧ flags &&& mask ≠ 0 := by
  rw [renderFlags, String.toList_ofList, List.mem_map]
  constructor
  · rintro ⟨⟨mask, name⟩, member, eq⟩
    change (if flags &&& mask = 0 then '-' else name) = letter at eq
    split at eq
    · exact (hne eq.symm).elim
    · subst name
      exact ⟨mask, member, by assumption⟩
  · rintro ⟨mask, member, active⟩
    exact ⟨(mask, letter), member, ite_eq_right active⟩

#guard renderFlags 0x80000000 == "--------------------"
#guard renderFlags 0x00010014 == "---Di---c-----------"
#guard renderFlags 0xffffffff == "suSDiadAcEjItTeCFNPV"

def canReadFlags (kind : IO.FS.FileType) : Bool := kind == .file || kind == .dir

#guard !canReadFlags .symlink

end Lsattr

@[extern "lu_inode_flags"] private opaque inodeFlags (path : @& String) : IO UInt32

private def printInodeFlags (path : System.FilePath) : IO Unit := do
  match ← (inodeFlags path.toString).toBaseIO with
  | .error e => reportError "lsattr" s!"reading {path}: {describeError e}"
  | .ok flags => IO.println s!"{Lsattr.renderFlags flags} {path}"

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
          if Lsattr.canReadFlags child.type then printInodeFlags entry.path
    else if Lsattr.canReadFlags info.type then
      printInodeFlags path
    else
      reportError "lsattr" s!"unsupported file type: {path}"

def runLsattr : Applet := TextApplet.run "lsattr [-d] [FILE]..." fun args => do
  let (directory, files) ← IO.ofExcept (Lsattr.parse args)
  for file in files do listInodeFlags (System.FilePath.mk file) directory
  -- BusyBox continues past individual file diagnostics and exits successfully.
  return exitOk

abbrev LsattrApplet := AppletTag "lsattr" runLsattr

end Lutils
