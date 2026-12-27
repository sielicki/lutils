# SPDX-License-Identifier: Apache-2.0
"""Binary formatting, row suppression and operand boundaries for od."""

from command_cases import coreutils
from corpus import Case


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
    *coreutils("od", "big-endian-unsigned", ("--endian=big", "-An", "-tu2"), stdin=b"abcdefg\n"),
    *coreutils("od", "character-width", ("-w4", "-Ax", "-tc"), stdin=b"abcdefg\n"),
    *coreutils("od", "unsigned-window", ("-j1", "-N3", "-An", "-tu1"), stdin=b"abcdefg\n"),
    Case("gnu", "od", "control-characters", ("-c", "-w8"), stdin=ROW + b" \\~\x7f\xff"),
    Case("gnu", "od", "window-over-files",
         ("--address-radix=d", "--skip-bytes=0x3", "--read-bytes=05", "--format=x2",
          "--endian=big", "--width=4", "first", "-", "last"),
         stdin=b"cdef", files=(("first", b"ab"), ("last", b"ghijk"))),
    Case("gnu", "od", "suppress-across-files", ("-w4", "-j", "2", "-N", "13", "-tu2", "a", "b"),
         files=(("a", b"xxabcdab"), ("b", b"cdabcdabc"))),
    Case("gnu", "od", "explicit-little", ("--endian=little", "-w8", "-tx4"), stdin=ROW[:11]),
    Case("gnu", "od", "bare-width", ("--width", "-Ax", "-tu1"), stdin=ROW * 3),
    Case("gnu", "od", "zero-count", ("-j3", "-N0", "-Ad"), stdin=ROW),
    Case("gnu", "od", "skip-past-end", ("-j17", "-tx1"), stdin=ROW),
    Case("gnu", "od", "unaligned-width", ("-w3", "-tx2"), stdin=ROW[:5]),
]
