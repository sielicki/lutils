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
