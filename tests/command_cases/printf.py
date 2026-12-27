# SPDX-License-Identifier: Apache-2.0
"""GNU shell words and numeric directives, including repeated format passes."""

from corpus import Case


CASES = [
    Case("gnu", "printf", "quoted-line", (r"%q\n", "a b")),
    Case("gnu", "printf", "quoted-space", ("%q", "some text")),
    Case("gnu", "printf", "quoted-words", (r"[%q]\n", "", "word", "a'b", "$HOME", "a\nb")),
    Case("gnu", "printf", "missing-word", ("[%q][%q]", "")),
    Case("gnu", "printf", "padded-hex", ("%08x", "17")),
    Case("gnu", "printf", "hex-operand", ("%d", "0x2a")),
    Case("gnu", "printf", "radix-and-sign", ("%#06X %+.4i %#o %u", "052", "-0xF", "9", "-1")),
    Case("gnu", "printf", "integer-precision", ("[%6.4d|%-4x|%.0o]", "12", "43", "0")),
    Case("gnu", "printf", "fixed-fraction", ("%.3f", "1.25")),
    Case("gnu", "printf", "round-to-even", ("%.0f,%.0f,%+08.2f", "2.5", "3.5", "-0")),
    Case("gnu", "printf", "scientific", ("%.2e %G", ".5", "1e7")),
    Case("gnu", "printf", "repeat-mixed", (r"%s:%08x=%.3f%%\n", "a", "17", ".5", "b", "0xff")),
]
