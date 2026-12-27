# SPDX-License-Identifier: Apache-2.0
"""Directory comparisons for the nixpkgs checkpoint builder."""

from corpus import Case


CASES = [
    Case("gnu", "diff", "checkpoint", ("-ur", "old", "new"),
         files=(("old/src/data", b"first\nbefore\n"), ("new/src/data", b"first\nafter\n"),
                ("old/keep", b"k"), ("new/keep", b"k")),
         mtimes_ns=(("old/src/data", 1000000000123456789),
                    ("new/src/data", 1000000001234567890))),
    Case("gnu", "diff", "brief-tree", ("-rq", "a", "b"),
         files=(("a/left", b"x"), ("b/right", b"x"),
                ("a/common/nested", b"x"), ("b/common/nested", b"y"))),
    Case("gnu", "diff", "equal-tree", ("--recursive", "a", "b"),
         files=(("a/sub/data", b"same"), ("b/sub/data", b"same"))),
    Case("gnu", "diff", "binary-tree", ("-r", "a", "b"),
         files=(("a/data", b"\0a"), ("b/data", b"\0b"))),
]
