# SPDX-License-Identifier: Apache-2.0
"""Compare output formats, ignored changes and recursive directories against GNU diff."""

from corpus import Case


def compare(name, args, left=b"foo\nbar\n", right=b"foo\nbaz\n"):
    return Case("gnu", "diff", name, (*args, "a", "b"), files=(("a", left), ("b", right)),
                mtimes_ns=(("a", 1000000000000000000), ("b", 1000000000000000000)))


CASES = [
    compare("short-labels", ("-u", "-L", "a", "-L", "b")),
    compare("zero-context", ("-U0", "-L", "a", "-L", "b")),
    compare("zero-context-timestamps", ("-U0",)),
    compare("context-labels", ("-c", "-L", "a", "-L", "b")),
    compare("context-timestamps", ("-c",)),
    compare("normal-labels", ("-L", "left", "-L", "right")),
    compare("color-never", ("--color=never",)),
    compare("context-insertion", ("-C", "1", "-Lold", "--label=new"),
            b"a\nb\nc\nd\n", b"a\nb\nadded\nc\nd\n"),
    compare("unified-deletion", ("--unified=1", "-Lold", "-Lnew"),
            b"a\nb\nc\nd\ne\n", b"a\nb\nd\ne\n"),
    compare("ignore-regex", ("-I", "ba.")),
    compare("ignore-several", ("-I", "^old", "--ignore-matching-lines=new$"),
            b"old note\n", b"note new\n"),
    compare("ignore-partial", ("-I", "^bar$")),
    compare("ignore-space", ("-w",), b"a \n", b"a\n"),
    compare("ignore-internal-space", ("--ignore-all-space",), b"a \tb\nc\n", b"ab\nc\n"),
    compare("keep-leading-space", ("--ignore-space-change",), b" a\n", b"a\n"),
    compare("ignore-trailing", ("-Z",), b"a \n", b"a\n"),
    compare("keep-internal-space", ("--ignore-trailing-space",), b"a b \n", b"ab\n"),
    compare("ignore-blank", ("-B",), b"a\n\n", b"a\n"),
    compare("ignore-space-only-line", ("-BZ",), b"a\n \t\nb\n", b"a\nb\n"),
    compare("keep-nonblank", ("--ignore-blank-lines",), b"a\n \nb\n", b"a\nb\n"),
    Case("gnu", "diff", "exclude-log", ("-r", "-x", "*.log", "d1", "d2"),
         files=(("d1/a.log", b"1"), ("d2/a.log", b"2"))),
    Case("gnu", "diff", "exclude-nested", ("-rq", "--exclude=tmp", "-x*.log", "d1", "d2"),
         files=(("d1/tmp/only", b"1"), ("d2/nested/a.log", b"2"),
                ("d1/nested/data", b"left"), ("d2/nested/data", b"right"))),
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
