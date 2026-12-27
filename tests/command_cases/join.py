# SPDX-License-Identifier: Apache-2.0
"""Reference cases for join field selection and matching sorted records."""

from command_cases import coreutils
from corpus import Case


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


ORDERED = (("a", b"a 1\nb 2\n"), ("b", b"b 3\nc 4\n"))

CASES += [
    *coreutils("join", "include-left", ("-a1", "a", "b"), files=ORDERED),
    *coreutils("join", "only-unmatched-right", ("-v2", "a", "b"), files=ORDERED),
    *coreutils("join", "outer-auto", ("-a1", "-a2", "-e", "X", "-o", "auto", "a", "b"),
               files=ORDERED),
    *coreutils("join", "different-headers", ("--header", "a", "b"), files=ORDERED),
    *coreutils("join", "nocheck-order", ("--nocheck-order", "a", "b"), files=ORDERED),
    *coreutils("join", "project-fields", ("-o", "1.2,2.2", "a", "b"), files=ORDERED),
    *coreutils("join", "outer-duplicates", ("-a", "1", "-a", "2", "a", "b"),
               files=(("a", b"a 1\nd 2\nd 3\ne 4\n"), ("b", b"b X\nc Y\nd Z\nd z\nf W\n"))),
    *coreutils("join", "both-unmatched", ("-v", "1", "-v", "2", "a", "b"), files=ORDERED),
    *coreutils("join", "project-outer", ("-a1", "-a2", "-12", "-t:", "-e", "?",
                                          "-o", "0,2.2,1.1,1.2,1.3,2.1", "a", "b"),
               files=(("a", b"red:a:\ngreen:c:end\n"), ("b", b"b:B\nc:C\n"))),
    *coreutils("join", "header-widths", ("--header", "-a1", "-a2", "-oauto", "-eX", "a", "b"),
               files=(("a", b"id first last\na Ann\nb Bob Bell extra\n"),
                      ("b", b"key city\nb Paris\nc Rome\n"))),
    *coreutils("join", "one-empty", ("-a2", "-o", "0 1.2 2.2", "-eX", "a", "b"),
               files=(("a", b""), ("b", b"b 3\nc 4\n"))),
    Case("gnu", "join", "strict-order", ("--check-order", "--header", "a", "b"),
         files=(("a", b"id L\na 1\nc 2\nb 3\n"), ("b", b"key R\na 4\nc 5\n"))),
    Case("gnu", "join", "warn-order", ("-a1", "a", "b"),
         files=(("a", b"a 1\nc 2\nb 3\n"), ("b", b"c C\n"))),
    Case("gnu", "join", "ignore-inversion", ("--nocheck-order", "-a1", "a", "b"),
         files=(("a", b"a 1\nc 2\nb 3\n"), ("b", b"c C\n"))),
]
