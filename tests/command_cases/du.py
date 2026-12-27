# SPDX-License-Identifier: Apache-2.0
"""Exercise du size accounting and operand handling on small fixtures."""

from command_cases import coreutils
from corpus import Case


CASES = [
    *coreutils("du", "apparent-kib-boundaries",
               ("--apparent-size", "zero", "below", "exact", "above"),
               files=(("zero", b""), ("below", b"a" * 1023),
                      ("exact", b"b" * 1024), ("above", b"c" * 1025))),
    *coreutils("du", "allocated-empty-and-tiny", ("empty", "tiny"),
               files=(("empty", b""), ("tiny", b"x"))),
    *coreutils("du", "literal-option-names", ("--bytes", "first", "--", "-s", "-b"),
               files=(("first", b"a"), ("-s", b"bc"), ("-b", b"def"))),
    *coreutils("du", "symlink-operands", ("-b", "alias", "dangling"),
               files=(("data", b"x" * 37),),
               links=(("alias", "data"), ("dangling", "missing"))),

    # GNU excludes directory metadata from apparent sizes.
    Case("gnu", "du", "implicit-current-directory", args=("-bs",),
         files=((".hidden", b"abc"), ("deep/sub/file", b"\x00\xff"))),
    Case("gnu", "du", "empty-directory-tree", args=("--summarize", "--bytes", "tree"),
         dirs=("tree/a/b", "tree/c")),
    Case("gnu", "du", "round-after-summing", args=("-s", "--apparent-size", "tree"),
         files=(("tree/first", b"a" * 511), ("tree/sub/second", b"b" * 513))),
    Case("gnu", "du", "independent-tree-totals", args=("-sb", "two", "one"),
         files=(("one/file", b"a"), ("two/sub/file", b"bc"), ("two/.extra", b"def"))),
    Case("gnu", "du", "directory-link-size", args=("-sb", "tree"),
         files=(("outside/file", b"x" * 73), ("tree/file", b"abc")),
         links=(("tree/link", "../outside"),)),
]

LINKS = dict(files=(("tree/sub/file", b"abc"),),
             hardlinks=(("tree/alias", "tree/sub/file"),))
SIBLINGS = dict(files=(("tree/left/a", b"a"), ("tree/right/sub/b", b"bc"),
                       ("tree/right/skip.log", b"data"), ("tree/own", b"12345678")))

CASES += [
    Case("gnu", "du", "hard-link-summary", ("-sb", "tree"), **LINKS),
    Case("gnu", "du", "hard-link-allocated", ("-s", "tree"), **LINKS),
    Case("gnu", "du", "hard-link-directory-rows", ("-b", "tree"), **LINKS),
    Case("gnu", "du", "hard-link-apparent", ("--apparent-size", "tree"), **LINKS),
    Case("gnu", "du", "count-both-links", ("-bls", "tree"), **LINKS),
    Case("gnu", "du", "hard-link-across-roots", ("-bc", "tree/alias", "tree/sub"), **LINKS),
    Case("gnu", "du", "sibling-totals", ("-b", "tree"), **SIBLINGS),
    Case("gnu", "du", "all-entries", ("-ab", "tree"), **SIBLINGS),
    Case("gnu", "du", "depth-still-sums", ("-b", "-d", "1", "tree"), **SIBLINGS),
    Case("gnu", "du", "root-depth", ("-b", "--max-depth=0", "tree"), **SIBLINGS),
    Case("gnu", "du", "exclude-glob", ("-sb", "--exclude=*.log", "tree"), **SIBLINGS),
    Case("gnu", "du", "exclude-subtree", ("-sb", "--exclude", "right", "tree"), **SIBLINGS),
    Case("gnu", "du", "separate-directories", ("-bSc", "tree"), **SIBLINGS),
    Case("gnu", "du", "unit-block", ("-s", "-B1", "tree"), **SIBLINGS),
    Case("gnu", "du", "one-filesystem", ("-x", "-s", "tree"), **SIBLINGS),
    Case("gnu", "du", "round-grand-total", ("--apparent-size", "-c", "a", "b"),
         files=(("a", b"a" * 511), ("b", b"b" * 513))),
    *coreutils("du", "null-terminated", ("-0", "-b", "line\nbreak"),
               files=(("line\nbreak", b"abc"),)),
    Case("gnu", "du", "human-readable", ("-sh", "data"), files=(("data", b"a"),)),
    Case("gnu", "du", "follow-operand-only", ("-bH", "alias"), files=(("tree/file", b"x"),),
         links=(("tree/sym", "file"), ("alias", "tree"))),
]
