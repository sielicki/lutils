-- SPDX-License-Identifier: Apache-2.0
import Lutils.Compression.Bzip2Decode
import Lutils.Compression.Bzip2Encode
import Lutils.Compression.Gzip
import Lutils.Compression.Xz
import Lutils.Compression.Zstd
import Lutils.Shared.Common

namespace Lutils

inductive Compression where
  | raw | gzip | bzip2 | xz | zstd | lzma
  deriving BEq, Inhabited

namespace Compression

/-- Decode or encode exactly one layer. Errors leave the caller's output untouched. -/
def transform (codec : Compression) (data : ByteArray) (encode : Bool) : Except String ByteArray :=
  match codec with
  | .raw => .ok data
  | .gzip => if encode then gzipEncode data else gzipDecode data
  | .bzip2 => if encode then bzip2Encode data else bzip2Decode data
  | .xz => if encode then xzEncode data else xzDecode data
  | .zstd => if encode then zstdEncode data else zstdDecode data
  | .lzma => if encode then lzmaEncode data else lzmaDecode data

def apply (codec : Compression) (data : ByteArray) (encode : Bool) : IO ByteArray :=
  IO.ofExcept (transform codec data encode)

def detect (data : ByteArray) : Compression :=
  let magic := (data.extract 0 6).toList
  if [0x1f, 0x8b].isPrefixOf magic then .gzip
  else if [66, 90, 104].isPrefixOf magic then .bzip2
  else if magic == [0xfd, 55, 122, 88, 90, 0] then .xz
  else if [0x28, 0xb5, 0x2f, 0xfd].isPrefixOf magic then .zstd
  else .raw

end Compression
end Lutils
