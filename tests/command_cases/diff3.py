# SPDX-License-Identifier: Apache-2.0
"""Compare ed scripts byte-for-byte with GNU diff3, including line addresses."""

from corpus import Case


def script(name, flags, left, base, right):
    return Case("gnu", "diff3", name, (*flags, "left", "base", "right"),
                files=(("left", left), ("base", base), ("right", right)))


# An insertion on the left shifts both a conflict and a right-only change.
SHIFTED = (b"mine\nstart\nL\nkeep\nold\nend\n",
           b"start\nB\nkeep\nold\nend\n",
           b"start\nR\nkeep\nnew\nend\n")

CASES = [
    script("ed-left-only", ("-e",), b"foo\nbar\n", b"foo\nbaz\n", b"foo\nbaz\n"),
    script("overlap-left-only", ("-x",), b"foo\nbar\n", b"foo\nbaz\n", b"foo\nbaz\n"),
    script("ed-shifted", ("-e",), *SHIFTED),
    script("overlap-shifted", ("-x",), *SHIFTED),
    script("merge-ed-shifted", ("-me",), *SHIFTED),
    script("merge-overlap-shifted", ("--merge", "--overlap-only"), *SHIFTED),
    script("ed-already-merged", ("--ed",), b"same\n", b"old\n", b"same\n"),
    script("overlap-right-only", ("-x",), b"old\n", b"old\n", b"new\n"),
    script("ed-append-delete", ("-e",), b"a\nb\nc\nd\n", b"a\nb\nc\nd\n",
           b"first\na\nd\nlast\n"),
    script("ed-empty-left", ("-e",), b"", b"", b".\n"),
    script("ed-dots", ("--ed",), b"top\nold\n", b"top\nold\n", b"top\n.\nplain\n..x\n"),
    script("overlap-deletion", ("--overlap-only",), b"a\nl1\nl2\n", b"a\nb\n", b"a\n"),
    script("overlap-adjacent", ("-x",), b"L\nb\n", b"a\nb\n", b"a\nR\n"),
    script("overlap-insertion", ("-x",), b"a\nL\nb\n", b"a\nb\n", b"a\nR\nb\n"),
]
