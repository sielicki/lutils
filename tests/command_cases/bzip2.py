# SPDX-License-Identifier: Apache-2.0
import bz2

from command_cases import busybox


CASES = [
    busybox("bzip2", "decode-file", ("-d", "src.bz2"),
            files=(("src.bz2", bz2.compress(b"kept\x00\xff")),)),
    busybox("bzip2", "decode-keep", ("-dk", "src.bz2"),
            files=(("src.bz2", bz2.compress(b"kept\x00\xff")),)),
    busybox("bzip2", "binary-stdin", ("-dc",), stdin=bz2.compress(b"text\x00\xff\n")),
    busybox("bzip2", "two-files", ("-dc", "a", "b"),
            files=(("a", bz2.compress(b"one")), ("b", bz2.compress(b"two")))),
]
