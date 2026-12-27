# SPDX-License-Identifier: Apache-2.0
import lzma

from command_cases import busybox


CASES = [
    busybox("xz", "binary-stdin", ("-dc",), stdin=lzma.compress(b"text\x00\xff\n")),
    busybox("xz", "two-files", ("-dc", "a", "b"),
            files=(("a", lzma.compress(b"one")), ("b", lzma.compress(b"two")))),
]
