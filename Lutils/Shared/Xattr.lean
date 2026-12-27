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

@[extern "lu_xattr_read_fd"] private opaque readDescriptor
    (fd : UInt32) (name : @& Option ByteArray) : IO (Except String ByteArray)
@[extern "lu_xattr_write_fd"] private opaque writeDescriptor
    (fd : UInt32) (name : @& ByteArray) (value : @& Option ByteArray) : IO (Except String Unit)

/-- Preserve raw attribute names and the identity of the open file. As with
`readRaw`, a missing value or unavailable xattr support is returned separately. -/
def readFd (fd : UInt32) (name : Option ByteArray) : IO (Except String ByteArray) :=
  readDescriptor fd (name.map (·.push 0))

/-- Set the value or ensure it is absent. Unsupported filesystems return
`.error` so that the caller can select the requested preservation policy. -/
def writeFd (fd : UInt32) (name : ByteArray) (value : Option ByteArray) : IO (Except String Unit) :=
  writeDescriptor fd (name.push 0) value

end Lutils.Xattr
