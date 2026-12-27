-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.FileStat

namespace Lutils.Filesystem

@[extern "lu_current_umask"] opaque currentMask : IO UInt32

def fileMode (path : String) : IO UInt32 := do
  return (← FileStat.read path true).mode.toUInt32

@[extern "lu_readlink"] private opaque readLink (path : @& String)
    (capacity : UInt32) : IO ByteArray

/-- A full buffer may be truncated. Try 256 bytes through 1 MiB, preserving
the raw target even if it contains invalid UTF-8. -/
def readLinkBytes (path : String) : IO ByteArray := do
  for exponent in [8:21] do
    let capacity : Nat := 2 ^ exponent
    let bytes ← readLink path capacity.toUInt32
    if bytes.size < capacity then return bytes
  throw (IO.userError "symbolic link target too long")

-- The only recoverable mkdir error is EEXIST. Retain its original diagnostic
-- even if the directory check itself fails.
@[extern "lu_mkdir_mode"] private opaque mkdirMode (path : @& String)
    (mode : UInt32) : IO (Option String)

def createDirMode (path : String) (mode : UInt32) (parents : Bool) : IO Unit := do
  let some message ← mkdirMode path mode | return
  if parents then
    if ← (System.FilePath.mk path).isDir then return
  throw (IO.userError message)

@[extern "lu_sed_replace_file"] private opaque publishEdit (input : @& IO.FS.Handle)
    (name backup pattern : @& String) (contents : @& ByteArray) : IO Unit

/-- Place the temporary file in the original directory without normalizing
path components that might be symbolic links. -/
def editTemplate (path : String) : String :=
  (path.dropEndWhile (· != '/')).copy ++ ".sedXXXXXX"

#guard editTemplate "file" == ".sedXXXXXX"
#guard editTemplate "/file" == "/.sedXXXXXX"
#guard editTemplate "a//../file" == "a//../.sedXXXXXX"

def replaceFile (input : IO.FS.Handle) (name backup : String) (contents : ByteArray) : IO Unit :=
  publishEdit input name backup (editTemplate name) contents

end Lutils.Filesystem
