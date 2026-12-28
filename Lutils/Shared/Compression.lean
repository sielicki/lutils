-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Bzip2Decode
import Lutils.Compression.Bzip2Encode
import Lutils.Compression.Gzip
import Lutils.Compression.Lzop
import Lutils.Compression.Xz
import Lutils.Compression.Zstd
import Lutils.Shared.Common

namespace Lutils

inductive Compression where
  | raw | gzip | bzip2 | xz | zstd | lzma | lzop
  deriving BEq, Inhabited

namespace Compression

/-- Decode exactly one layer. The caller decides when to publish the result. -/
def decode : Compression → ByteArray → Except String ByteArray
  | .raw => Except.ok
  | .gzip => gzipDecode
  | .bzip2 => bzip2Decode
  | .xz => xzDecode
  | .zstd => zstdDecode
  | .lzma => lzmaDecode
  | .lzop => Lzop.decode

def encode : Compression → ByteArray → Except String ByteArray
  | .raw => Except.ok
  | .gzip => gzipEncode
  | .bzip2 => bzip2Encode
  | .xz => xzEncode
  | .zstd => zstdEncode
  | .lzma => lzmaEncode
  | .lzop => fun data => .ok (Lzop.encode data)

def detect (data : ByteArray) : Compression :=
  let magic := (data.extract 0 6).toList
  if [0x1f, 0x8b].isPrefixOf magic then .gzip
  else if [66, 90, 104].isPrefixOf magic then .bzip2
  else if magic == [0xfd, 55, 122, 88, 90, 0] then .xz
  else if [0x28, 0xb5, 0x2f, 0xfd].isPrefixOf magic then .zstd
  else if data.extract 0 Lzop.magic.size == Lzop.magic then .lzop
  else .raw

end Compression
end Lutils
