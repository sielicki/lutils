# SPDX-License-Identifier: Apache-2.0
import bz2
import gzip
import lzma
from struct import pack

from command_cases import busybox


LEAD = bytes.fromhex("ed ab ee db 03 00") + bytes(90)
MAGIC = bytes.fromhex("8e ad e8 01")


def header(tag, kind, store):
    return (MAGIC + pack(">III", 0, 1, len(store)) +
            pack(">IIII", tag, kind, 0, 1) + store)


def entry(name, data):
    fields = (1, 0o100644, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(name) + 1, 0)
    prefix = b"070701" + b"".join(f"{n:08x}".encode() for n in fields) + name + b"\0"
    return prefix + bytes(-len(prefix) % 4) + data + bytes(-len(data) % 4)


CPIO = entry(b"data", b"\x00\xff\n") + entry(b"TRAILER!!!", b"")


def package(codec, payload):
    main = header(1125, 6, codec.encode() + b"\0")
    signature = header(1000, 4, pack(">I", len(main) + len(payload)))
    return LEAD + signature + bytes(-len(signature) % 8) + main + payload


def case(name, rpm):
    return busybox("rpm2cpio", name, ("sample.rpm",), files=(("sample.rpm", rpm),))


CASES = [
    case("gzip", package("gzip", gzip.compress(CPIO, mtime=0))),
    case("bzip2", package("bzip2", bz2.compress(CPIO, compresslevel=1))),
    case("xz", package("xz", lzma.compress(CPIO, preset=0))),
    case("bad-signature", LEAD + bytes(16)),
    case("bad-main", LEAD + header(1000, 4, bytes(4)) + bytes(4 + 16)),
]
