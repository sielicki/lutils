# SPDX-License-Identifier: Apache-2.0
"""Compare split output names and byte contents against both providers."""

from command_cases import coreutils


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
]
