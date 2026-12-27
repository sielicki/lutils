# SPDX-License-Identifier: Apache-2.0
"""Reference cases for join field selection and matching sorted records."""

from command_cases import coreutils


CASES = [
    *coreutils("join", "duplicate-groups", ("left", "right"),
               files=(("left", b"a L1\na L2\nb L3\nd L4\n"),
                      ("right", b"a R1\na R2\na R3\nc R4\nd R5\n"))),
    *coreutils("join", "different-key-columns", ("-1", "2", "-2", "3", "left", "right"),
               files=(("left", b"red a one\nblue c two\n"),
                      ("right", b"X 10 a first\nY 20 b second\nZ 30 c third\n"))),
    *coreutils("join", "mixed-blanks", ("-j", "2", "-", "right"),
               stdin=b"  apple\t a  10\n\tpear  b\t20\n",
               files=(("right", b"x   a\talpha\n  y\t\tb beta\n"),)),
    *coreutils("join", "empty-delimited-fields", ("-t", ":", "left", "right"),
               files=(("left", b":first:\na::end\n"),
                      ("right", b":start::last\na:middle:\n"))),
    *coreutils("join", "spaces-in-keys", ("-t|", "left", "-"),
               stdin=b"New York|NY\nSan Jose|CA",
               files=(("left", b"New Haven|one\nNew York|two\nSan Jose|three"),)),
    *coreutils("join", "missing-key-columns", ("-j", "2", "left", "right"),
               files=(("left", b"short\nlong a\n"),
                      ("right", b"single\npair a\n"))),
    *coreutils("join", "key-only-records", ("--", "-left", "right"),
               files=(("-left", b"a\naa\nab\nb\n"),
                      ("right", b"aa\nb\nbb\n"))),
    *coreutils("join", "empty-right", ("left", "right"),
               files=(("left", b"a one\na two\n"), ("right", b""))),
]
