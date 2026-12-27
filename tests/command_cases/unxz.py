# SPDX-License-Identifier: Apache-2.0
import lzma

from command_cases import busybox


CASES = [
    busybox("unxz", "binary-stdin", ("-c",), stdin=lzma.compress(b"text\x00\xff\n")),
    busybox("unxz", "two-files", ("-c", "a", "b"),
            files=(("a", lzma.compress(b"one")), ("b", lzma.compress(b"two")))),
]
