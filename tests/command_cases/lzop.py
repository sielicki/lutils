# SPDX-License-Identifier: Apache-2.0
"""Hand-framed LZO1X vectors. The compressed case uses a distance-one match."""

from struct import pack
from zlib import adler32

from command_cases import busybox


def archive(raw=b"", stored=None):
    fields = pack(">HHHBBIIIIB", 0x1030, 0x20A0, 0x940, 1, 5, 0x03000001, 0, 0, 0, 0)
    out = b"\x89LZO\0\r\n\x1a\n" + fields + pack(">I", adler32(fields))
    if raw:
        payload = raw if stored is None else stored
        out += pack(">III", len(raw), len(payload), adler32(raw)) + payload
    return out + bytes(4)


RUN = archive(b"A" * 41, bytes([18, 65, 32, 7, 0, 0, 17, 0, 0]))
CASES = [
    busybox("lzop", "empty", ("-dc",), stdin=archive()),
    busybox("lzop", "stored", ("-dc",), stdin=archive(b"binary\0\xff\n")),
    busybox("lzop", "overlap", ("-dc",), stdin=RUN),
    busybox("lzop", "verify", ("-t",), stdin=RUN),
    busybox("lzop", "named", ("-dc", "sample.lzo"), files=(("sample.lzo", RUN),)),
]
