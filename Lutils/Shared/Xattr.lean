-- SPDX-License-Identifier: Apache-2.0

namespace Lutils.Xattr

-- Missing attributes and unsupported filesystems carry their original error
-- message. Other failures, including a missing path, always raise an IO error.
@[extern "lu_xattr_read"] private opaque readRaw
    (path : @& String) (name : @& Option String) (noFollow : Bool) : IO (Except String ByteArray)

/-- Read a named value or the kernel's NUL-delimited list of names. -/
def read (path : String) (name : Option String) (noFollow : Bool) : IO ByteArray := do
  IO.ofExcept (← readRaw path name noFollow)

/-- A missing attribute is distinct from an empty value. -/
def read? (path name : String) (noFollow : Bool) : IO (Option ByteArray) := do
  return (← readRaw path (some name) noFollow).toOption

/-- `none` removes the attribute. `some` writes the bytes unchanged, including NULs. -/
@[extern "lu_xattr_write"] opaque write
    (path name : @& String) (value : @& Option ByteArray) (noFollow : Bool) : IO Unit

end Lutils.Xattr
