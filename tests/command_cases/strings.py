# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("strings", "ascii-and-tabs", stdin=b"abc\0a\t b\x7f\xfftail"),
    busybox("strings", "named-files", ("-f", "-n2", "-t", "d", "a", "b"),
            files=(("a", b"\0ab\nc"), ("b", b"x\xfftwo\0"))),
    busybox("strings", "stdin-label", ("-f",), stdin=b"tail"),
    busybox("strings", "hex-offset", ("-t", "x"), stdin=b"\0" * 15 + b"abcd"),
    busybox("strings", "octal-offset", ("-o", "-n", "1"), stdin=b"\0" * 8 + b"X"),
]
