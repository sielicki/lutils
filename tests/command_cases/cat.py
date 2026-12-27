# SPDX-License-Identifier: Apache-2.0
from command_cases import busybox


CASES = [
    busybox("cat", "busybox-binary-stdin", ("a", "-", "b"), stdin=b"\x00\xff",
            files=(("a", b"first"), ("b", b"last"))),
]
