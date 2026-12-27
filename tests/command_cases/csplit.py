# SPDX-License-Identifier: Apache-2.0
"""Check split positions, byte counts and both output files."""

from command_cases import coreutils
from corpus import Case


CASES = [
    *coreutils("csplit", "empty-prefix", ("-", "1"), stdin=b"only line\n"),
    *coreutils("csplit", "count-blank-lines", ("input", "4"),
               files=(("input", b"first\n\n\nfourth\nfifth\n"),)),
    *coreutils("csplit", "binary-records", ("-", "3"),
               stdin=b"a\x00b\r\n\x00\nlast\x00byte\n"),
    *coreutils("csplit", "long-record", ("input", "2"),
               files=(("input", b"x" * 8193 + b"\nnext\n"),)),
    *coreutils("csplit", "first-blank", ("-", "/^$/"),
               stdin=b"intro\n \n\nbody\n\nend\n"),
    *coreutils("csplit", "first-numbered-header", ("input", "/^part [0-9][0-9]*$/"),
               files=(("input", b"part 1a\npart \npart 12\ntext\npart 13\n"),)),
    *coreutils("csplit", "unterminated-match", ("-", "/end$/"),
               stdin="café\nend here\nthe end".encode()),
    # GNU BRE repetition must consume at least one literal dot.
    Case("gnu", "csplit", "repeated-dot", args=("-", r"/^a\.\+b$/"),
         stdin=b"ab\naxb\na...b\ntail\n"),
]
