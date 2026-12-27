# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("sha3sum", "empty"),
    busybox("sha3sum", "default", stdin=b"abc"),
    busybox("sha3sum", "sha3-256", ("-a", "256"), stdin=bytes(range(256))),
    busybox("sha3sum", "sha3-384", ("-a384", "a", "b"),
            files=(("a", b"text\n"), ("b", b"\0\xff"))),
    busybox("sha3sum", "sha3-512", ("-a", "512", "-"), stdin=b"x" * 72),
]
