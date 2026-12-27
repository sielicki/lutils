-- SPDX-License-Identifier: Apache-2.0

namespace Lutils

/-- Perform one successful read from a borrowed descriptor, retrying EINTR.
A short block may be followed by more data. The caller controls the block size and
decides whether to combine consecutive reads. -/
@[extern "lu_read_once"] opaque Descriptor.readOnce (fd capacity : UInt32) : IO ByteArray

/-- Read up to 4096 bytes from stdin without waiting for a full block.
Use only when stdin has no unread buffered data from another reader. -/
def readPipeChunk : IO ByteArray := Descriptor.readOnce 0 4096

/-- Don't read past a record boundary on a shared stdin, even in libc. -/
def readPipeByte : IO ByteArray := Descriptor.readOnce 0 1

end Lutils
