# SPDX-License-Identifier: Apache-2.0
"""Reference cases for nl numbering, padding and input boundaries."""

from command_cases import coreutils


CASES = [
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
