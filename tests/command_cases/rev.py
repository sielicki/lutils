# SPDX-License-Identifier: Apache-2.0
"""Compare record and operand boundaries with util-linux rev."""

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
    Case("behavior", "rev", "zero-short", reference="util-linux",
         args=("-0",), stdin=b"ab\0cd\0"),
    Case("behavior", "rev", "zero-embedded-newlines", reference="util-linux",
         args=("--zero",), stdin=b"\0ab\ncd\0\0ef\ngh\n"),
    Case("behavior", "rev", "zero-empty-input", reference="util-linux",
         args=("-0",)),
    Case("behavior", "rev", "zero-file-boundaries", reference="util-linux",
         args=("-00", "--zero", "--", "-0", "--zero"),
         files=(("-0", b"first\0tail"), ("--zero", b"next\nfile\0"))),
    Case("behavior", "rev", "zero-after-terminator", reference="util-linux",
         args=("--", "-0"), files=(("-0", b"ab\0cd\nef\n"),)),
    # The C locale rejects multibyte input before reversal.
    Case("behavior", "rev", "combining-marks", reference="util-linux",
         stdin="ae\u0301x\nA\u030a\u0301b".encode(), locales=("C.UTF-8",)),
    Case("behavior", "rev", "split-utf8-character", reference="util-linux",
         stdin=b"a" * 8191 + "🙂中z\n".encode(), locales=("C.UTF-8",)),
    Case("behavior", "rev", "zero-split-utf8-character", reference="util-linux",
         args=("--zero",), stdin=b"a" * 8191 + "🙂中\nz\0é\u0301x".encode(),
         locales=("C.UTF-8",)),
]
