-- SPDX-License-Identifier: Apache-2.0
import Lutils.Shared.Common

namespace Lutils

inductive Compression where
  | raw | gzip | bzip2 | xz | zstd | lzma
  deriving BEq, Inhabited

namespace Compression

@[extern "lu_tar_filter"] private opaque filterBytes (data : @& ByteArray)
    (codec : UInt8) (encode : Bool) : IO ByteArray

/-- Match native/tar_filter.cpp. Plain data never loads a codec. -/
def apply (codec : Compression) (data : ByteArray) (encode : Bool) : IO ByteArray :=
  match codec with
  | .raw => pure data
  | .gzip => filterBytes data 1 encode
  | .bzip2 => filterBytes data 2 encode
  | .xz => filterBytes data 3 encode
  | .zstd => filterBytes data 4 encode
  | .lzma => filterBytes data 5 encode

def detect (data : ByteArray) : Compression :=
  let magic := (data.extract 0 6).toList
  if [0x1f, 0x8b].isPrefixOf magic then .gzip
  else if [66, 90, 104].isPrefixOf magic then .bzip2
  else if magic == [0xfd, 55, 122, 88, 90, 0] then .xz
  else if [0x28, 0xb5, 0x2f, 0xfd].isPrefixOf magic then .zstd
  else .raw

end Compression
end Lutils
