# SPDX-License-Identifier: Apache-2.0
"""Compare line and operand boundaries with util-linux rev."""

from corpus import Case


CASES = [
    Case("behavior", "rev", "outer-blank-lines", reference="util-linux",
         stdin=b"\n\nx\nab\n\n\n"),
    Case("behavior", "rev", "mixed-line-endings", reference="util-linux",
         stdin=b"ab\r\ncd\nef\rgh\r"),
    Case("behavior", "rev", "embedded-controls", reference="util-linux",
         stdin=b"a\vb\fc\bd\t \n"),
    Case("behavior", "rev", "long-middle-line", reference="util-linux",
         stdin=b"ab\nstart" + b"0123456789" * 2000 + b"end\ncd"),
    Case("behavior", "rev", "unterminated-file-boundary", reference="util-linux",
         args=("first", "empty", "last"),
         files=(("first", b"abc"), ("empty", b""), ("last", b"def\ngh"))),
    Case("behavior", "rev", "repeat-after-double-dash", reference="util-linux",
         args=("data", "--", "--help", "data"),
         files=(("data", b"abc\n"), ("--help", b"def\n"))),
    # The C locale rejects multibyte input before reversal.
    Case("behavior", "rev", "combining-marks", reference="util-linux",
         stdin="ae\u0301x\nA\u030a\u0301b".encode(), locales=("C.UTF-8",)),
    Case("behavior", "rev", "split-utf8-character", reference="util-linux",
         stdin=b"a" * 8191 + "🙂中z\n".encode(), locales=("C.UTF-8",)),
]
