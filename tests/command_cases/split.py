# SPDX-License-Identifier: Apache-2.0
"""Compare split output names and byte contents against both providers."""

from command_cases import coreutils
from corpus import Case


LINES = b"beta 10\nalpha 2\nalpha 1\nalpha 1\n"


CASES = [
    *coreutils("split", "default-exact-thousand", stdin=b"row\n" * 1000),
    *coreutils("split", "default-trailing-fragment", ("input", "part-"),
               files=(("input", b"\n" * 1000 + b"tail"),)),
    *coreutils("split", "empty-file-ignores-stdin", ("--bytes=4", "empty"),
               files=(("empty", b""),), stdin=b"unused\n"),
    *coreutils("split", "suffix-after-az", ("-b", "1", "-", "piece-"),
               stdin=bytes(range(27))),
    *coreutils("split", "utf8-byte-cuts", ("--bytes", "2", "text", "out/part-"),
               files=(("text", "a中🙂z".encode()),), dirs=("out",)),
    *coreutils("split", "mixed-line-endings", ("--lines=2", "-", "row-"),
               stdin=b"one\r\n\nleft\rright\n\0\xff\nlast"),
    # Place the CR and LF on opposite sides of the 64 KiB read boundary.
    *coreutils("split", "crlf-across-reads", ("-l", "1", "records"),
               files=(("records", b"a" * 65535 + b"\r\nnext\n"),)),
    *coreutils("split", "byte-cut-before-read-end", ("-b", "65535", "data"),
               files=(("data", b"x" * 65535 + b"\0\xff"),)),
    *coreutils("split", "decimal-lines", ("-d", "-l", "2"), stdin=LINES),
    *coreutils("split", "numeric-start", ("-l2", "--numeric-suffixes=7"), stdin=LINES),
    *coreutils("split", "extra-suffix", ("-l2", "--additional-suffix=.txt"), stdin=LINES),
    *coreutils("split", "custom-width", ("-a3", "-b2", "-", "p-"), stdin=b"a\0bc\xff"),
    *coreutils("split", "hex-lines", ("-x", "-l1"), stdin=b"data\n" * 17),
    # GNU 9.12 misreads initial a-f digits. Start at 9 and count through f to 10.
    # check_split.py covers a letter in the starting value directly.
    Case("gnu", "split", "hex-start", ("--hex-suffixes=9", "-b1K", "--suffix-length=3"),
         stdin=b"x" * (7 * 1024 + 2)),
    Case("gnu", "split", "grow-suffix", ("-d", "-b1"), stdin=bytes(range(92))),
    Case("gnu", "split", "record-separator", ("-t", ":", "-l1"), stdin=b"abc::d\ne:f"),
    Case("gnu", "split", "zero-separator", (r"--separator=\0", "-l2"), stdin=b"a\0\0b\nc\0d"),
    Case("gnu", "split", "line-bytes", ("-C", "10"), stdin=LINES),
    Case("gnu", "split", "line-bytes-long", ("--line-bytes=5",), stdin=b"ab\n0123456789\nx\ny"),
    Case("gnu", "split", "line-bytes-cross-read", ("-C65539",),
         stdin=b"a\n" + b"x" * 65534 + b"\nend\n"),
    Case("gnu", "split", "equal-chunks", ("-n", "2"), stdin=b"abcd\0ef"),
    Case("gnu", "split", "line-chunks", ("-n", "l/2"), stdin=b"one\nlonger line\nlast\n"),
    Case("gnu", "split", "line-skips-chunks", ("--number=l/4", "records", "chunk-"),
         files=(("records", b"X" * 65540 + b"\na\nb"),)),
    Case("gnu", "split", "round-robin", ("-n", "r/2"), stdin=LINES),
    Case("gnu", "split", "round-robin-spanning", ("-nr/3", "-t:"), stdin=b"X" * 65540 + b"::a:b"),
    Case("gnu", "split", "short-input", ("-n5",), stdin=b"ab"),
    Case("gnu", "split", "omit-empty", ("-n5", "-e"), stdin=b"ab"),
]
