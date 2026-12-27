# SPDX-License-Identifier: Apache-2.0
"""Exercise more with a pipe for stdout so no interactive pager is used."""

from corpus import Case

CASES = [
    Case("behavior", "more", "empty", reference="util-linux"),
    Case("behavior", "more", "binary", stdin=b"a\xff\0b\r\nlast", reference="util-linux"),
    Case("behavior", "more", "empty-pipe-before-file", ("file",),
         files=(("file", b"contents\n"),), reference="util-linux"),
    Case("behavior", "more", "single-file", ("file",), stdin=b"prefix",
         files=(("file", b"no newline"),), reference="util-linux"),
    Case("behavior", "more", "several-files", ("a", "b", "c"),
         files=(("a", b"one\n"), ("b", b""), ("c", b"last")), reference="util-linux"),
    Case("behavior", "more", "long-line", stdin=b"x" * 65537 + b"\n", reference="util-linux"),
]
