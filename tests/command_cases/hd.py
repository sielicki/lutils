# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("hd", "binary", stdin=b"A\x00\xff ~\n"),
    busybox("hd", "repeat", stdin=b"A" * 48 + b"tail"),
    busybox("hd", "verbose", ("-v",), stdin=b"B" * 48),
    busybox("hd", "two-files", ("a", "b"), files=(("a", b"0123456789"), ("b", b"abcdefgh"))),
]
