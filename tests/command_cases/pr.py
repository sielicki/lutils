# SPDX-License-Identifier: Apache-2.0
"""GNU pr page order, column alignment and unpaginated output."""
from corpus import Case


LINES = b"beta 10\nalpha 2\nalpha 1\nalpha 1\n"

CASES = [
    Case("gnu", "pr", "across", ("-T", "-2", "-a", "-w40"), stdin=LINES),
    Case("gnu", "pr", "numbers", ("-T", "-n"), stdin=LINES),
    Case("gnu", "pr", "double-space", ("-T", "-d"), stdin=LINES),
    Case("gnu", "pr", "margin", ("-T", "-o", "4"), stdin=LINES),
    Case("gnu", "pr", "separator", ("-T", "-s,", "-2"), stdin=LINES),
    Case("gnu", "pr", "balanced", ("-T", "-3", "-s:"),
         stdin=b"1\n2\n3\n4\n5\n6\n7"),
    Case("gnu", "pr", "column-pages", ("-T", "-l2", "-2", "-s"),
         stdin=b"a\nb\nc\nd\ne\nf\ng\n"),
    Case("gnu", "pr", "truncate", ("-T2a", "-w", "14", "-s:"),
         stdin=b"abcdefghijk\n12345678\nz\n"),
    Case("gnu", "pr", "numbered-columns", ("-T", "-n", "-2", "-o2", "-w40"),
         stdin=b"one\ntwo\nthree\nfour\nfive\n"),
    Case("gnu", "pr", "strip-form-feeds", ("-T", "-n"),
         stdin=b"before\f\nafter\n\fend"),
    Case("gnu", "pr", "keep-form-feeds", ("-t",),
         stdin=b"before\f\nafter\n\fend"),
    Case("gnu", "pr", "tabs", ("-T", "-2", "-a", "-w32"),
         stdin=b"x\ty\n1234567\nz\nab\tc\n"),
    Case("gnu", "pr", "files", ("-T", "-n", "one", "--", "-two"),
         files=(("one", b"\xff\nfirst\n"), ("-two", b"second\n"))),
    Case("gnu", "pr", "too-narrow", ("-T", "-2", "-w2"), stdin=LINES),
]
