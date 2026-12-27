# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("sha3sum", "empty"),
    busybox("sha3sum", "default", stdin=b"abc"),
    busybox("sha3sum", "sha3-256", ("-a", "256"), stdin=bytes(range(256))),
    busybox("sha3sum", "silent-check", ("-cs", "-a256", "list"),
            files=(("abc", b"abc"),
                   ("list", b"3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532  abc\n"))),
    busybox("sha3sum", "sha3-384", ("-a384", "a", "b"),
            files=(("a", b"text\n"), ("b", b"\0\xff"))),
    busybox("sha3sum", "sha3-512", ("-a", "512", "-"), stdin=b"x" * 72),
]
