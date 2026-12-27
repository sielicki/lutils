# SPDX-License-Identifier: Apache-2.0
"""Check split positions, byte counts and the names and contents of emitted files."""

from command_cases import coreutils
from corpus import Case


LINES = b"beta 10\nalpha 2\nalpha 1\nalpha 1\n"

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
    Case("gnu", "csplit", "quiet-suffix", ("-s", "-f", "part", "-b", "%03d", "-", "2"),
         stdin=LINES),
    Case("gnu", "csplit", "quiet-elide", ("-s", "-z", "-", "1"), stdin=LINES),
    Case("gnu", "csplit", "quiet-suppress", ("-s", "--suppress-matched", "-", "2"),
         stdin=LINES),
    Case("gnu", "csplit", "formatted-suffix",
         ("--prefix=part", "--suffix-format=%%-%#05X.out", "-n4", "-", "2"), stdin=LINES),
    Case("gnu", "csplit", "elide-renumbers",
         ("--elide-empty-files", "--digits=3", "-fpart", "-", "/^beta/"), stdin=LINES),
    Case("gnu", "csplit", "suppress-only-first-match",
         ("--suppress-matched", "-", "/^MARK$/"), stdin=b"\xff\nMARK\n\x00\nMARK\nend"),
    Case("gnu", "csplit", "suppress-final",
         ("--suppress-matched", "-b%.3o", "-", "2"), stdin=b"first\nlast"),
    Case("gnu", "csplit", "elide-both",
         ("-zq", "--suppress-matched", "-", "1"), stdin=b"one\n"),
    Case("gnu", "csplit", "bad-suffix-type", ("-b", "%s", "-", "2"), stdin=LINES),
    Case("gnu", "csplit", "multiple-conversions", ("-b", "%d%u", "-", "2"), stdin=LINES),
]
