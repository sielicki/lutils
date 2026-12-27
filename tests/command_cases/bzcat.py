# SPDX-License-Identifier: Apache-2.0
import bz2

from command_cases import busybox


CASES = [
    busybox("bzcat", "binary-stdin", (), stdin=bz2.compress(b"text\x00\xff\n")),
    busybox("bzcat", "two-files", ("a", "b"),
            files=(("a", bz2.compress(b"one")), ("b", bz2.compress(b"two")))),
]
