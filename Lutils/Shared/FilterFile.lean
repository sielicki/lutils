-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common
import Lutils.Shared.CopyFile
import Lutils.Shared.Xattr

namespace Lutils.Compression

private def sameFile (a b : FileStat) : Bool :=
  a.device == b.device && a.inode == b.inode

-- Reads can update atime. Size, mtime and the identity of the entry must stay fixed.
private def unchanged (a b : FileStat.Snapshot) : Bool :=
  sameFile a.info b.info && b.info.links == 1 && a.info.size == b.info.size &&
  a.info.mode == b.info.mode && a.info.uid == b.info.uid && a.info.gid == b.info.gid &&
  a.info.modified == b.info.modified && a.modifiedNs == b.modifiedNs

private theorem unchanged_identity (a b : FileStat.Snapshot) (h : unchanged a b = true) :
    a.info.device = b.info.device ∧ a.info.inode = b.info.inode ∧ b.info.links = 1 := by
  simp only [unchanged, sameFile, Bool.and_eq_true, beq_iff_eq, and_assoc] at h
  exact ⟨h.1, h.2.1, h.2.2.1⟩

private def checkPath (path : String) (expected : FileStat.Snapshot) : IO Unit := do
  unless unchanged expected (← FileStat.snapshot path false) do
    throw (IO.userError s!"{path}: file changed")

private def readSource (path : String) (source : FileStat.Snapshot) (fd : UInt32) : IO ByteArray := do
  unless unchanged source (← FileStat.fstat fd) do
    throw (IO.userError s!"{path}: file changed while opening")
  let mut bytes := ByteArray.empty
  repeat
    let chunk ← CopyFile.readChunk fd
    if chunk.isEmpty then break
    bytes := bytes.fastAppend chunk
    if (bytes.size : Int) > source.info.size then break
  unless source.info.size == (bytes.size : Int) && unchanged source (← FileStat.fstat fd) do
    throw (IO.userError s!"{path}: file changed while reading")
  return bytes

-- With an extended ACL, the group mode bits represent the mask. Copy the
-- source ACL or clear any inherited one before restoring those bits.
private def copyAccess (input output : UInt32) : IO Unit := do
  if System.Platform.isLinux then
    let key := "system.posix_acl_access"
    let acl ← Xattr.read? s!"/proc/self/fd/{input}" key false
    let dest := s!"/proc/self/fd/{output}"
    if acl != (← Xattr.read? dest key false) then Xattr.write dest key acl false

-- Create privately beside the destination. Publish only a closed, complete file.
-- A hard link cannot replace another entry, including a dangling symlink.
private def publish (dest : System.FilePath) (bytes : ByteArray)
    (input : UInt32) (source : CopyFile.Stat) : IO FileStat.Snapshot := do
  let suffix := hexEncode (← IO.getRandomBytes 16)
  let temp := dest.parent.getD "." / s!".lutils-filter-{suffix}"
  let identity ← IO.mkRef (none : Option FileStat)
  let some fd ← CopyFile.create temp.toString | throw (IO.userError "File exists")
  try
    let target ← Descriptor.withFd fd (checkClose := true) fun output => do
      identity.set (some (← FileStat.fstat output).info)
      CopyFile.writeChunk output bytes
      source.applyOwner (.inl output)
      let written ← FileStat.fstat output
      if written.info.uid != source.uid || written.info.gid != source.gid ||
          written.info.size != (bytes.size : Int) then
        throw (IO.userError s!"{dest}: output size or ownership changed")
      source.applyTimes (.inl output)
      copyAccess input output
      -- A new byte stream must never inherit set-ID bits.
      CopyFile.setMode output (source.mode &&& 0o777).toUInt32
      FileStat.fstat output
    checkPath temp.toString target
    IO.FS.hardLink temp dest
    return target
  finally
    if let some created ← identity.get then
      if sameFile created (← FileStat.read temp.toString false) then IO.FS.removeFile temp

/-- Never remove an operand until both descriptors have closed successfully and
the source and published output still refer to the files we checked. -/
def filterFile (path dest : String) (keep : Bool)
    (transform : ByteArray → Except String ByteArray) : IO Unit := do
  let source ← FileStat.snapshot path false
  let attrs := CopyFile.Stat.ofSnapshot source
  unless attrs.regular && source.info.links == 1 do
    throw (IO.userError s!"{path}: expected a regular file with one link")
  let target ← Descriptor.withFd (← CopyFile.openInput path true) (checkClose := true) fun fd => do
    let bytes ← readSource path source fd
    let output ← IO.ofExcept (transform bytes)
    checkPath path source
    publish dest output fd attrs
  checkPath dest target
  unless keep do
    checkPath path source
    IO.FS.removeFile path

end Lutils.Compression
