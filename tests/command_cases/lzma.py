# SPDX-License-Identifier: Apache-2.0
import lzma

from command_cases import busybox


CASES = [
    busybox("lzma", "binary-stdin", ("-dc",), stdin=lzma.compress(b"text\x00\xff\n", format=lzma.FORMAT_ALONE)),
    busybox("lzma", "two-files", ("-dc", "a", "b"),
            files=(("a", lzma.compress(b"one", format=lzma.FORMAT_ALONE)), ("b", lzma.compress(b"two", format=lzma.FORMAT_ALONE)))),
]
