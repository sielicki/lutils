# SPDX-License-Identifier: Apache-2.0
"""Pin widths and avoid interactive merge mode."""

from corpus import Case

CASES = [
    Case("gnu", "sdiff", name, (*flags, "left", "right"),
         files=(("left", left), ("right", right)))
    for name, flags, left, right in (
        ("identical", (), b"a\nb\n", b"a\nb\n"),
        ("suppress-identical", ("-s",), b"one\n", b"one\n"),
        ("left-column", ("-l", "-w", "30"), b"one\nx\n", b"one\ny\n"),
        ("suppress", ("--suppress-common-lines",), b"a\nb\nc\n", b"a\nB\nc\n"),
        ("left-tail", ("--width=30",), b"one\nlast\n", b"one\n"),
        ("right-tail", ("--width=30",), b"one\n", b"one\nlast\n"),
        ("clipping", ("-w", "30"), b"a long line of text\n", b"short\n"),
    )
]
