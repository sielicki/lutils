-- SPDX-License-Identifier: Apache-2.0

namespace Lutils

/-- Read up to 4096 bytes from stdin without waiting for a full block.
Use only when stdin has no unread buffered data from another reader. -/
@[extern "lu_pipe_chunk"] opaque readPipeChunk : IO ByteArray

end Lutils
