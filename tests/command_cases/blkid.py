# SPDX-License-Identifier: Apache-2.0
import struct
import uuid

from command_cases import busybox


ID = uuid.UUID("325b6fa1-a2b3-4c5d-86e7-1234567890ab").bytes


def ext(compat, incompat):
    data = bytearray(128 * 1024)
    struct.pack_into("<H", data, 1024 + 56, 0xef53)
    struct.pack_into("<III16s16s", data, 1024 + 92, compat, incompat, 0, ID, b"data disk")
    return bytes(data)


def xfs():
    data = bytearray(128 * 1024)
    struct.pack_into(">4sI", data, 0, b"XFSB", 4096)
    data[32:48] = ID
    data[108:120] = b"archive     "
    return bytes(data)


CASES = [
    busybox("blkid", "ext2", ("disk",), files=(("disk", ext(0, 0)),), modes=(("disk", 0o400),)),
    busybox("blkid", "ext3-and-ext4", ("a", "b"), files=(("a", ext(4, 0)), ("b", ext(4, 64)))),
    busybox("blkid", "xfs", ("disk",), files=(("disk", xfs()),)),
    busybox("blkid", "unrecognized", ("disk",), files=(("disk", bytes(128 * 1024)),)),
]
