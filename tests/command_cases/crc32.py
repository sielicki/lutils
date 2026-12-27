# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("crc32", "empty"),
    busybox("crc32", "check-vector", stdin=b"123456789"),
    busybox("crc32", "operands", ("a", "-", "b"), stdin=b"\0\xff",
            files=(("a", b"abc\n"), ("b", bytes(range(256))))),
]
