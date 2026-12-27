# SPDX-License-Identifier: Apache-2.0
"""Binary formatting, row suppression and operand boundaries for od."""

from command_cases import coreutils


ROW = bytes(range(16))
RUNS = ROW * 3 + b"\xff" * 32 + ROW

CASES = [
    *coreutils("od", "empty-offset", ("-Ax",)),
    *coreutils("od", "octal-byte-range", ("-b", "-A", "d"), stdin=bytes(range(256))),
    *coreutils("od", "odd-hex-words", ("-x", "-An"), stdin=b"\x00\xff\xff\x00\x80"),
    *coreutils("od", "hex-offset-tail", ("-Ax", "-t", "x1"), stdin=ROW + ROW[:11]),
    *coreutils("od", "separate-repeat-runs", ("-to2", "-Ao"), stdin=RUNS),
    *coreutils("od", "verbose-repeat-runs", ("-v", "-to2", "-Ao"), stdin=RUNS),
    *coreutils("od", "partial-zero-row", ("-An", "-to1"), stdin=bytes(47)),
    *coreutils("od", "word-across-files", ("-tx2", "head", "empty", "tail"),
               files=(("head", ROW[:15]), ("empty", b""), ("tail", b"\xfe\xdc\xba"))),
    *coreutils("od", "stdin-between-files", ("-Ad", "-tx1", "first", "-", "last"),
               stdin=ROW, files=(("first", b"\xff"), ("last", b"\x80\x00"))),
]
