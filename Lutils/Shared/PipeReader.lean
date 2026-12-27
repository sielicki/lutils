-- SPDX-License-Identifier: Apache-2.0

namespace Lutils

@[extern "lu_pipe_chunk"] private opaque readStdinChunk (capacity : USize) : IO ByteArray

/-- Read up to 4096 bytes from stdin without waiting for a full block.
Use only when stdin has no unread buffered data from another reader. -/
def readPipeChunk : IO ByteArray := readStdinChunk 4096

/-- Don't read past a record boundary on a shared stdin, even in libc. -/
def readPipeByte : IO ByteArray := readStdinChunk 1

end Lutils
