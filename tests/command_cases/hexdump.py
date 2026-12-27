# SPDX-License-Identifier: Apache-2.0
"""Compare hexdump's row formatting and squeezing with util-linux."""

from corpus import Case


CASES = [
    Case("behavior", "hexdump", "empty-input", args=("-C",),
         reference="util-linux"),
    Case("behavior", "hexdump", "empty-octal", args=("-b",),
         reference="util-linux"),
    Case("behavior", "hexdump", "canonical-all-bytes", args=("--canonical",),
         stdin=bytes(range(256)), reference="util-linux"),
    Case("behavior", "hexdump", "canonical-nine-byte-tail", args=("-C",),
         stdin=bytes(range(16)) + b"\x1f !|~\x7f\x80\xffZ", reference="util-linux"),
    Case("behavior", "hexdump", "separate-repeat-runs", args=("-C",),
         stdin=b"A" * 48 + b"B" * 32 + b"A" * 16, reference="util-linux"),
    Case("behavior", "hexdump", "repeat-across-files",
         args=("-C", "--", "-b", "empty", "rest"),
         files=(("-b", b"ab" * 11), ("empty", b""), ("rest", b"ab" * 5 + b"!")),
         reference="util-linux"),
    Case("behavior", "hexdump", "word-across-files", args=("first", "second"),
         files=(("first", bytes(range(15))), ("second", b"\xfe\x81")),
         reference="util-linux"),
    Case("behavior", "hexdump", "hex-odd-byte", args=("--two-bytes-hex",),
         stdin=b"\x00\x80\xff\x7f\x34\x12\xff", reference="util-linux"),
    Case("behavior", "hexdump", "hex-full-row", args=("-x",),
         stdin=bytes(range(16)), reference="util-linux"),
    Case("behavior", "hexdump", "octal-no-squeezing", args=("-b", "-v"),
         stdin=b"\x00\x07\x08\x3f\x40\x7f\x80\xff" * 6, reference="util-linux"),
    Case("behavior", "hexdump", "octal-partial-repeat", args=("--one-byte-octal",),
         stdin=b"\xff" * 47, reference="util-linux"),
]
