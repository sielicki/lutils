# SPDX-License-Identifier: Apache-2.0
import lzma

from command_cases import busybox


CASES = [
    busybox("xzcat", "binary-stdin", (), stdin=lzma.compress(b"text\x00\xff\n")),
    busybox("xzcat", "two-files", ("a", "b"),
            files=(("a", lzma.compress(b"one")), ("b", lzma.compress(b"two")))),
]
