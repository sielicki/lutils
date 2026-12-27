# SPDX-License-Identifier: Apache-2.0
"""Compare bounded dd transfers and the files they create."""

from command_cases import coreutils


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
]
