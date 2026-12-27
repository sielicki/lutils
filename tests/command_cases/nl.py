# SPDX-License-Identifier: Apache-2.0
"""Reference cases for nl numbering, padding and input boundaries."""

from command_cases import coreutils
from corpus import Case


LINES = b"beta 10\nalpha 2\nalpha 1\nalpha 1\n"

CASES = [
    *coreutils("nl", "zero-padded", ("-n", "rz", "-w4"), stdin=LINES),
    *coreutils("nl", "left-aligned", ("-nln", "-w3", "-s:", "-v9"), stdin=b"a\nb\n"),
    *coreutils("nl", "right-aligned", ("-nrn", "-w3", "-v999"), stdin=b"a\nb\n"),
    *coreutils("nl", "matching-body", ("-bpalpha",), stdin=LINES),
    Case("gnu", "nl", "basic-regexp",
         ("-b", r"p^\([[:alpha:]]\+\):\1$", "-nrz", "-w2", "-i3"),
         stdin=b"x:x\nx:y\n\nabc:abc\nabc:abcd\n"),
    Case("gnu", "nl", "empty-match",
         ("--body-numbering=p^$", "--number-format=ln", "--number-width=3"),
         stdin=b"abc\n\n \n\n"),
    Case("gnu", "nl", "regexp-across-files",
         ("-bpalpha", "--starting-line-number=9", "--line-increment=2", "--number-separator=:",
          "-nln", "--number-format=rz", "-w2", "a", "b"),
         files=(("a", b"xalpha\nbeta\n"), ("b", b"alpha\n"))),
    Case("gnu", "nl", "invalid-regexp", ("-bp\\", "missing")),
    *coreutils("nl", "whitespace-lines", stdin=b"\n \n\t\n\n\ntext\n\n"),
    *coreutils("nl", "count-every-blank", ("-ba", "-v0", "-i3", "-w2"),
               stdin=b"\n\nfirst\n\nlast\n\n"),
    *coreutils("nl", "unnumbered-padding", ("-b", "n", "-w", "3", "-s", " | "),
               stdin=b"alpha\n\n  beta\n"),
    *coreutils("nl", "outgrow-width", ("-bt", "-v98", "-i2", "-w2", "-s:"),
               stdin=b"first\n\nsecond\nthird\n"),
    *coreutils("nl", "zero-increment", ("-v", "7", "-i", "0"),
               stdin=b"one\ntwo\n\nthree\n"),
    *coreutils("nl", "empty-separator", ("-w", "1", "-s", ""),
               stdin=b"a\n\nb\n"),
    *coreutils("nl", "continue-across-inputs", ("-v5", "-i4", "first", "empty", "-", "last"),
               stdin=b"middle\n\n", files=(("first", b"one\n"), ("empty", b""), ("last", b"end\n"))),
    *coreutils("nl", "option-like-file", ("--", "-bn"),
               files=(("-bn", "café\n中\n".encode()),)),
]
