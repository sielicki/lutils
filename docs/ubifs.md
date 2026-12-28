<!-- SPDX-License-Identifier: Apache-2.0 -->
# UBIFS on-flash nodes

Import `Lutils.Shared.Ubifs.Scan` and open `Lutils.Ubifs` to work with
`ByteArray` values in pure Lean. The library models the simple-key layouts
of UBIFS formats 4 and 5, with read-only compatibility version 0. The input
starts at a node or at the beginning of a logical eraseblock (LEB), after
any UBI headers and physical flash mapping have been removed.

```lean
import Lutils.Shared.Ubifs.Scan

open Lutils.Ubifs

def commit : Node := ⟨10, 0, .commitStart 9⟩
#guard (commit.encode.bind Node.decode).toOption == some commit

def readLog (superBytes logBytes : ByteArray) : Result (Array (Nat × Node)) := do
  let first ← Node.readAt superBytes 0
  let .superblock sb := first.node.payload | throw .kind
  let volume : Volume := ⟨sb, 0⟩
  volume.scan 3 logBytes
```

The example reads the first log LEB of an unauthenticated image. An
authenticated image requires the caller to supply the digest width in
bytes as the second field of `Volume`. A successful read makes no claim
about the authenticity of those bytes.

## Choosing a reader

| API | Input and checks |
| --- | --- |
| `Wire.readLE`, `Wire.writeLE` | Unsigned 8, 16, 32 and 64-bit fields. Short reads and overflow return errors. |
| `Header.readAt` | The 24-byte common header at an 8-byte boundary. Checks magic, kind, group, reserved bytes and the kind's length range. |
| `Frame.readAt` | Also requires all declared bytes and verifies the CRC. Returns the raw body. |
| `Node.decode`, `Node.encode` | Exactly one node. Interpret the payload and enforce its local constraints. Encoding derives the type, full length and CRC. |
| `Node.readAt` | A node and its complete alignment gap or external padding. Returns the next aligned offset. |
| `Volume.readAt` | An LEB number, its bytes or a prefix, and a byte offset. Also checks volume-specific placement, sizes and references. |
| `Volume.scan` | One complete LEB. Returns offset and node pairs in physical order, including padding nodes. Stops on error. |

The CRC uses the reflected polynomial with seed `0xffffffff` and no final
complement. It covers offsets 8 through `length - 1`. The length includes
the common header and excludes all alignment gaps. Ordinary gaps of up to
seven bytes may contain any values. A padding node has length 28 and
specifies how many additional bytes to skip. The scanner also accepts
8, 16 or 24 bytes of `0xce` filler and an all-`0xff` erased suffix.
See Linux's [node I/O](https://github.com/torvalds/linux/blob/v6.12/fs/ubifs/io.c)
and [scanner](https://github.com/torvalds/linux/blob/v6.12/fs/ubifs/scan.c).

## Layout and validation

The table gives total node lengths in bytes. The field order and type codes
follow [Linux ubifs-media.h](https://github.com/torvalds/linux/blob/v6.12/fs/ubifs/ubifs-media.h).
The individual body codecs use offsets relative to the end of the common header.

| Code | Node | Length | Selected checks |
| --- | --- | --- | --- |
| 0 | Inode | 160 + attached bytes | Up to 4096 attached bytes, nanoseconds, flags, file size, compression |
| 1 | Data | 48 + stored bytes | One to 4096 decoded bytes, plain length, encrypted block padding, compression |
| 2, 3 | Directory or extended attribute entry | 56 + name length + 1 | Key type, target type, 1–255 name bytes and terminator. Target zero can record deletion. |
| 4 | Truncation | 56 | Strictly decreasing sizes within the simple-key file limit |
| 5 | Padding | 28 | Zero group and sequence, aligned end including skipped bytes |
| 6 | Superblock | 4096 | Format, flags, simple key, LEB areas, journal head count, fanout, reserve and time granularity |
| 7 | Master | 512 | Flags, accounting alignment and root length. Volume reads check addresses and space totals against the same pre-resize geometry. |
| 8 | Journal reference | 64 | Head 0–2, aligned bud position, including a reference at the end of a full LEB |
| 9 | Index | 28 + count × (20 + digest width) | Nonempty table, level, uniform widths, sorted keys, target lengths and alignment |
| 10 | Commit start | 32 | 64-bit commit number |
| 11 | Orphan | 32 + count × 8 | Nonempty inode list, high bit of the commit word marks the last record |
| 12 | Authentication | 24 + HMAC bytes | 1–64 bytes, matching the supplied digest width on volume reads |
| 13 | Signature | 64 + signature bytes | PKCS#7 type code, exact nonzero length, reserved bytes |

[Simple keys](https://github.com/torvalds/linux/blob/v6.12/fs/ubifs/key.h)
occupy eight bytes in an index branch and a zero-extended 16-byte slot in
leaves. The second word combines the type with a 29-bit block number or
name hash. Equal branch keys are allowed only for name collisions.
Volume reads recompute signed-byte R5 hashes or the little-endian writer
variant of the test hash. Names and timestamps preserve their raw on-flash
values. Extended attribute names exclude embedded NULs. Directory name
bytes can contain arbitrary values when the volume supports encryption.

The checks draw on Linux's [superblock](https://github.com/torvalds/linux/blob/v6.12/fs/ubifs/sb.c),
[master](https://github.com/torvalds/linux/blob/v6.12/fs/ubifs/master.c),
[index](https://github.com/torvalds/linux/blob/v6.12/fs/ubifs/tnc_misc.c)
and [journal replay](https://github.com/torvalds/linux/blob/v6.12/fs/ubifs/replay.c)
readers. This is a strict subset. It requires zero reserved bytes, canonical
padding nodes and nonempty names, blocks and authentication payloads.

## Scope and evidence

The library performs no I/O, mounting, UBI mapping or flash operations.
It excludes the bit-packed LEB properties tree (LPT), cross-LEB traversal,
master selection, recovery, replay, group reconstruction, filesystem
consistency checking and file extraction. LZO, zlib, Zstandard and encrypted
data remain opaque. The library does not verify cryptographic hashes,
HMACs or signatures.
Successful parsing alone cannot establish that an image is mountable.

The named theorems in [Lutils/Proofs.lean](../Lutils/Proofs.lean) cover
wire integer round trips, bounds, key fields, reserved hash offsets, frame
CRC acceptance, orphan flags and cursor progress. They do not prove
end-to-end filesystem correctness. The [modules](../Lutils/Shared/Ubifs)
include Lean regression guards for independently laid-out records, CRC
corruption, truncation, invalid metadata, typed round trips and a multi-node
log LEB. GitHub Actions checks them during Lean elaboration.
