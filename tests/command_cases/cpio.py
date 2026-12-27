# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


def entry(name, data=b"", mode=0o100644):
    fields = (1, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(name) + 1, 0)
    header = b"070701" + b"".join(f"{n:08X}".encode() for n in fields) + name + b"\0"
    return header + bytes(-len(header) % 4) + data + bytes(-len(data) % 4)


ARCHIVE = (entry(b"dir", mode=0o40755) + entry(b"dir/data", b"\x00\xffA") +
           entry(b"empty") + entry(b"TRAILER!!!", mode=0))

RAW_NAMES = entry(b"raw-\xff", b"\x00\xff") + entry(b"plain", b"text") + entry(b"TRAILER!!!", mode=0)

CASES = [
    busybox("cpio", "raw-listing", ("-t",), stdin=RAW_NAMES),
    busybox("cpio", "control-listing", ("-t",), stdin=entry(b"a\tb\x7fc") + ARCHIVE),
    busybox("cpio", "literal-question", ("-i", "--to-stdout", "raw-[?]"),
            stdin=entry(b"raw-?", b"literal") + RAW_NAMES),
    busybox("cpio", "raw-stdout", ("-i", "--to-stdout"), stdin=RAW_NAMES),
    busybox("cpio", "raw-glob", ("-i", "--to-stdout", "raw-*"), stdin=RAW_NAMES),
    busybox("cpio", "skip-raw", ("-i", "--to-stdout", "plain"), stdin=RAW_NAMES),
    busybox("cpio", "listing", ("-t",), stdin=ARCHIVE),
    busybox("cpio", "filtered", ("--list", "--quiet", "-F", "archive", "dir/*"),
            files=(("archive", ARCHIVE),)),
    busybox("cpio", "stdout", ("-i", "--to-stdout", "dir/data"), stdin=ARCHIVE),
    busybox("cpio", "short-header", ("-t",), stdin=b"070701"),
]
