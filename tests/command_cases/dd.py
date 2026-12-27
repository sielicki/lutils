# SPDX-License-Identifier: Apache-2.0
"""Compare bounded dd transfers, including updates to existing files."""

from command_cases import coreutils


PAIR = (("src", b"abc"), ("dst", b"123456"))


CASES = [
    *coreutils("dd", "default-block-limit", ("count=1", "status=none"),
               stdin=bytes(range(256)) * 2 + b"extra"),
    *coreutils("dd", "byte-records", ("bs=1", "skip=2", "count=3", "status=none"),
               stdin=b"ab\x00\xff\ncd"),
    *coreutils("dd", "pipe-to-file", ("of=out", "bs=3", "status=none"),
               stdin=b"abc\x00de\x80f"),
    *coreutils("dd", "file-window",
               ("if=in", "of=out", "skip=1", "count=2", "bs=4", "status=none"),
               files=(("in", b"skipdata\x00\xff\x80\nmore"),)),
    *coreutils("dd", "block-larger-than-copy-chunk",
               ("if=in", "bs=65537", "count=1", "status=none"),
               files=(("in", bytes(range(256)) * 256 + b"xy"),)),
    *coreutils("dd", "count-past-eof",
               ("if=in", "bs=5", "skip=1", "count=4", "status=none"),
               files=(("in", b"skip!12345xy"),)),
    *coreutils("dd", "skip-to-eof",
               ("if=in", "of=out", "bs=3", "skip=2", "status=none"),
               files=(("in", b"abcdef"),)),
    *coreutils("dd", "zero-count-creates-file",
               ("of=out", "count=0", "status=none"), stdin=b"unused"),
    *coreutils("dd", "empty-file-over-stdin",
               ("if=empty", "of=out", "status=none"),
               files=(("empty", b""),), stdin=b"unused"),
    *coreutils("dd", "preserve-tail",
               ("if=src", "of=dst", "conv=notrunc", "status=none"), files=PAIR),
    *coreutils("dd", "seek-truncate",
               ("if=src", "of=dst", "seek=1", "bs=1", "status=none"), files=PAIR),
    *coreutils("dd", "sync-short",
               ("if=src", "of=dst", "conv=sync", "bs=8", "status=none"), files=PAIR),
    *coreutils("dd", "binary-suffix",
               ("if=src", "of=dst", "bs=1K", "status=none"), files=PAIR),
    *coreutils("dd", "reblock",
               ("if=src", "of=dst", "ibs=1", "obs=2", "status=none"), files=PAIR),
    *coreutils("dd", "fullblock",
               ("if=src", "of=dst", "iflag=fullblock", "status=none"), files=PAIR),
    *coreutils("dd", "patch-middle",
               ("of=dst", "bs=2", "seek=1", "conv=sync,notrunc", "status=none"),
               files=PAIR, stdin=b"X"),
    *coreutils("dd", "output-record-offset",
               ("if=src", "of=dst", "ibs=2", "obs=3", "skip=1", "seek=3", "status=none"),
               files=PAIR),
    *coreutils("dd", "decimal-record",
               ("bs=1kB", "count=1", "status=none"), stdin=b"a" * 1000 + b"extra"),
]
